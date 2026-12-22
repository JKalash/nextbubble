import { createCipheriv, createDecipheriv, createHash, createHmac, randomBytes } from 'node:crypto'
import { setTimeout as pause } from 'node:timers/promises'
import { Failure } from './ai.mjs'
import { operatorAllowance } from './config.mjs'

const secret = () => randomBytes(32).toString('base64url')
const digest = value => createHash('sha256').update(value).digest()
const allowed = (row) => {
  if (!row) throw new Failure(401,'sign_in')
  return row
}
async function transaction(pool, fn) {
  const db = await pool.connect()
  try {
    await db.query('BEGIN')
    const result = await fn(db)
    await db.query('COMMIT')
    return result
  } catch (error) {
    await db.query('ROLLBACK')
    throw error
  } finally { db.release() }
}

// Only the two conditional usage updates are safe to repeat after a lost
// acknowledgment. Don't retry a reservation, provider call or whole request.
// Avoid adding more work on pool saturation, statement timeouts or bad grants.
const transientWrite = new Set(['ECONNRESET','EPIPE','08003','08006','40001','40P01','57P01'])
async function settle(pool, sql, args) {
  try {
    await pool.query(sql,args)
    return {retried:false}
  } catch (error) {
    // pg also reports an unexpected socket close without an error code.
    if (!transientWrite.has(error?.code) && !(error?.code == null &&
        error?.message === 'Connection terminated unexpectedly')) throw error
    await pause(75 + Math.floor(Math.random()*75))
    await pool.query(sql,args)
    return {retried:true}
  }
}

export function store(pool, master, limits) {
  if (master.length !== 32) throw new Error('MASTER_KEY must decode to 32 bytes')
  const keyed = (purpose,value) => createHmac('sha256', master).update(purpose).update(value).digest()
  const practiceTag = keyId => keyed('practice-key:v1:',keyId)
  const encryptionKey = keyed('refresh','v1')
  function seal(token, subject) {
    const iv = randomBytes(12)
    const cipher = createCipheriv('aes-256-gcm', encryptionKey, iv)
    cipher.setAAD(subject)
    const body = Buffer.concat([cipher.update(token,'utf8'),cipher.final()])
    return Buffer.concat([iv,cipher.getAuthTag(),body])
  }
  function open(data, subject) {
    const cipher = createDecipheriv('aes-256-gcm', encryptionKey, data.subarray(0,12))
    cipher.setAAD(subject)
    cipher.setAuthTag(data.subarray(12,28))
    return Buffer.concat([cipher.update(data.subarray(28)),cipher.final()]).toString()
  }

  // Compare expiry against wall time even if a transaction had to wait.
  async function account(db, token, lock=false) {
    const {rows} = await db.query(`SELECT a.id, a.incarnation, a.original_id, a.paid_until, a.checked_at, a.verified_at, s.expires,
      a.verified_at<=clock_timestamp()-interval '24 hours' AS due
      FROM sessions s JOIN accounts a ON a.id=s.account WHERE s.digest=$1 AND s.expires>clock_timestamp()
      ${lock ? 'FOR UPDATE OF a' : ''}`,[digest(token)])
    return allowed(rows[0])
  }
  // Always lock the account before its session, as in cascading deletion. A
  // separate statement sees logout even when the join used an earlier snapshot.
  async function lockSession(db,token,id) {
    const {rows} = await db.query(`SELECT 1 FROM sessions
      WHERE digest=$1 AND account=$2 AND expires>clock_timestamp() FOR UPDATE`,[digest(token),id])
    allowed(rows[0])
  }

  const checks = new Map()
  async function verifyGrant({id,incarnation},refreshIdentity) {
    const {rows:[row]} = await pool.query(`SELECT encrypted_refresh,subject FROM accounts
      WHERE id=$1 AND incarnation=$2 AND verified_at<=clock_timestamp()-interval '24 hours'`,[id,incarnation])
    if (!row) return
    // Release the database connection while waiting for Apple. A concurrent
    // logout, deletion or new authorization must be able to finish first.
    const grant = open(row.encrypted_refresh,row.subject)
    let subject
    try { subject = await refreshIdentity(grant) }
    catch {
      // Only an explicit rejection (null) or a verified different subject
      // ends sessions. Leave an inconclusive check due so account() denies
      // access unless another check or a fresh sign-in succeeded meanwhile.
      return
    }
    if (subject !== null && (typeof subject !== 'string' || !subject)) return
    await transaction(pool,async db => {
      // Only a still-due, identical grant can accept this result. This also
      // fences off late responses from another replica after a successful check.
      const result = await db.query(`SELECT 1 FROM accounts WHERE id=$1 AND incarnation=$2
        AND encrypted_refresh=$3 AND verified_at<=clock_timestamp()-interval '24 hours' FOR UPDATE`,
        [id,incarnation,row.encrypted_refresh])
      if (!result.rowCount) return
      if (subject === null || !keyed('subject:',subject).equals(row.subject)) {
        await db.query('DELETE FROM sessions WHERE account=$1',[id])
      } else {
        await db.query('UPDATE accounts SET verified_at=clock_timestamp() WHERE id=$1',[id])
      }
    })
  }

  // The SQL lease outlasts Apple's eight-second request deadline. A crash
  // before acknowledgement leaves the sealed grant available for another try.
  async function deliverRevocation(job,revoke) {
    try {
      await revoke(open(job.encrypted_refresh,job.subject))
      await pool.query(`DELETE FROM pending_revocations
        WHERE subject=$1 AND encrypted_refresh=$2 AND attempt=$3`,
        [job.subject,job.encrypted_refresh,job.attempt])
      return true
    } catch {
      // Never log a grant, response body or database arguments.
      return false
    }
  }

  // Check again at reservation, even when the app has cached a higher cap.
  const pilot = limits.privatePilot === true && limits.salesEnabled === false
  const billing = limits.revenueCat
  if (billing && (limits.salesEnabled !== false || limits.privatePilot)) throw Error('Conflicting billing modes')
  const proRequired = limits.proRequired === true
  if (proRequired && !billing) throw Error('Pro-only QA requires RevenueCat sandbox billing')
  const pilotColumn = pilot
    ? '(SELECT expires_at FROM pilot_access WHERE profile=$2 AND expires_at>statement_timestamp()) AS tester_until,'
    : ''
  async function allowance(db, user, requested, canRefresh=false) {
    // Take one database timestamp after waiting for the account lock. A
    // transaction can start yesterday, and the burst window crosses midnight.
    // The provider deadline is 35 seconds. Release a stranded reservation
    // after two minutes even if periodic cleanup has not run yet.
    const {rows:[counts]} = await db.query(`SELECT statement_timestamp() AS observed, ${pilotColumn}
      count(*) FILTER(WHERE kind='reply' AND charged)::int AS reply,
      count(*) FILTER(WHERE kind='guidance' AND charged)::int AS guidance,
      count(*) FILTER(WHERE kind='translation' AND charged)::int AS translation,
      count(*) FILTER(WHERE kind='reply' AND charged AND NOT pending)::int AS reply_settled,
      count(*) FILTER(WHERE kind='guidance' AND charged AND NOT pending)::int AS guidance_settled,
      count(*) FILTER(WHERE kind='translation' AND charged AND NOT pending)::int AS translation_settled,
      count(*) FILTER(WHERE started>statement_timestamp()-interval '1 minute')::int AS burst
      FROM (SELECT kind,started,pending,billable AND started>=date_trunc('day',statement_timestamp(),'UTC')
          AND (NOT pending OR started>statement_timestamp()-interval '2 minutes') AS charged
        FROM usage WHERE account=$1 AND started>=least(date_trunc('day',statement_timestamp(),'UTC'),
          statement_timestamp()-interval '1 minute')) recent`,pilot ? [user.id,user.incarnation] : [user.id])
    const now = counts.observed.getTime()
    const verified = billing ? await billing.access(db,user.incarnation) : undefined
    const paid = billing ? Boolean(verified.revenueCat)
      : limits.salesEnabled === true && user.paid_until > now && user.checked_at > now-86400000
    const testerUntil = counts.tester_until ?? undefined
    // A missing grant is not an exhausted daily allowance. Resolve stale
    // grants before rejecting a request, without spending a request ID or budget.
    const operator = Boolean(verified && limits.proAccounts?.has(verified.billingCustomerID))
    const locked = proRequired && !paid && !operator
    if (locked && requested) {
      if (!verified.billingVerificationPending) throw new Failure(403,'pro_required')
      if (canRefresh) return null
      throw new Failure(503,'allowance_unverified')
    }
    const cap = locked ? {reply:0,guidance:0,translation:0} : operator ? operatorAllowance : paid || testerUntil ? limits.plus : limits.free
    const remaining = Object.fromEntries(Object.keys(cap).map(k=>[k,Math.max(0,cap[k]-counts[k])]))
    // Count only slots that a refund could actually restore at the current
    // cap. After a downgrade, settled usage alone may exhaust the free tier.
    const held = Object.fromEntries(Object.keys(cap).map(k=>
      [k,Math.max(0,cap[k]-counts[k+'_settled']-remaining[k])]))
    // A null result asks the caller to verify outside the account lock.
    // No usage, request ID or budget has been reserved at this point.
    if (canRefresh && verified?.billingVerificationPending && !remaining[requested] &&
        counts[requested] < limits.plus[requested]) return null
    // A provider outage should not look like a daily limit if a successful
    // refresh could cover this request. Leave the other free tools available.
    if (requested && verified?.billingVerificationPending && !remaining[requested] &&
        !held[requested] && counts[requested+'_settled'] < limits.plus[requested]) {
      throw new Failure(503,'allowance_unverified')
    }
    // The device profile survives repeat sign-ins but ends at deletion.
    // Only the purchase token may link a new account to an old transaction.
    return {observed:counts.observed,budget:paid || operator ? limits.global : limits.freeGlobal ?? limits.global,accountID:user.incarnation,appAccountToken:limits.salesEnabled === true ? user.id : undefined,
      ...verified, ...(proRequired && !operator && {proRequired}), ...(pilot ? {pilotEligible:true, testerUntil} : {}),
      paid,remaining,held,cap,burst:counts.burst,expires:user.expires,
      reset:new Date((Math.floor(now/86400000)+1)*86400000)}
  }
  // Existing deployments without the optional table continue serving chat.
  // Never publish a link if runtime cannot also remove it.
  let linksEnabled = false
  function requireLinks() {
    if (!linksEnabled) throw new Failure(503,'links_unavailable')
  }
  async function ownLinks(token,fn) {
    requireLinks()
    return transaction(pool,async db=>{
      const {id,incarnation} = await account(db,token,true)
      await lockSession(db,token,id)
      return fn(db,incarnation)
    })
  }
  return {
    // A changed key would split one Apple user into two accounts, make the
    // old grant unreadable and still allow old session digests to match.
    async bind({stage, team, bundle}) {
      // Resolve the migration columns as the runtime role before creating a
      // binding or serving traffic. No account data is returned.
      await pool.query(`SELECT a.incarnation,a.authorized_at,a.verified_at,a.subscription_attempt,
        a.subscription_applied,s.issued_at
        FROM accounts a JOIN sessions s ON a.id=s.account LIMIT 0`)
      await pool.query('SELECT pending FROM usage LIMIT 0')
      await pool.query('SELECT subject,encrypted_refresh,queued_at,retry_at,attempt FROM pending_revocations LIMIT 0')
      await pool.query('SELECT minute,source_tag,attempts FROM login_windows LIMIT 0')
      if (pilot) await pool.query('SELECT profile,expires_at FROM pilot_access LIMIT 0')
      // Both background cleanup and the request paths need write privileges.
      const {rows:[grants]} = await pool.query(`SELECT
        has_table_privilege('pending_revocations','INSERT') AND
        has_table_privilege('pending_revocations','UPDATE') AND
        has_table_privilege('pending_revocations','DELETE') AND
        (SELECT relpersistence='u' FROM pg_class WHERE oid='login_windows'::regclass) AND
        has_table_privilege('login_windows','INSERT') AND
        has_table_privilege('login_windows','UPDATE') AND
        has_table_privilege('login_windows','DELETE') AND
        (SELECT relpersistence='u' FROM pg_class WHERE oid='practice_challenges'::regclass) AND
        NOT EXISTS (SELECT FROM unnest(ARRAY['practice_keys','practice_budget','practice_challenges']) AS tables(rel)
          CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE']) AS grants(priv)
          WHERE NOT has_table_privilege(rel,priv)) AS complete`)
      if (!grants.complete) throw new Error('Incomplete runtime grants')
      if (billing) {
        if (stage!=='global') throw Error('RevenueCat sandbox requires its own database')
        await billing.bind()
      }
      const expected = keyed('service-binding:v1:', JSON.stringify([stage,team,bundle,...(billing?.binding ?? [])]))
      // A unique row serializes competing first launches. Read in a new
      // statement so a concurrent winner is visible after ON CONFLICT.
      await pool.query(`INSERT INTO service_binding(tag)
        SELECT $1::bytea WHERE NOT EXISTS (SELECT FROM accounts) AND NOT EXISTS (SELECT FROM pending_revocations)
        ON CONFLICT DO NOTHING`,[expected])
      const {rows:[row]} = await pool.query('SELECT tag FROM service_binding WHERE singleton')
      if (!row?.tag.equals(expected)) throw new Error('Database binding mismatch')
      const {rows:[links]} = await pool.query(`SELECT
        has_table_privilege(to_regclass('bubbleprint_links'),'SELECT') AND
        has_table_privilege(to_regclass('bubbleprint_links'),'INSERT') AND
        has_table_privilege(to_regclass('bubbleprint_links'),'DELETE') AS enabled`)
      linksEnabled = links.enabled === true
    },
    async createLink(token,ciphertext,days) {
      return ownLinks(token,async(db,owner)=>{
        // This account lock serializes creates, revokes and deletion across replicas.
        const {rowCount} = await db.query('SELECT FROM bubbleprint_links WHERE owner=$1 AND expires>now() LIMIT 10',[owner])
        if (rowCount>=10) throw new Failure(429,'link_limit')
        const {rows:[link]} = await db.query(`INSERT INTO bubbleprint_links(id,owner,ciphertext,expires)
          VALUES ($1,$2,$3,statement_timestamp()+$4::int*interval '24 hours') RETURNING id,expires`,
          [randomBytes(16).toString('base64url'),owner,ciphertext,days])
        return link
      })
    },
    async listLinks(token) {
      return ownLinks(token,async(db,owner)=>(await db.query(
        'SELECT id,expires FROM bubbleprint_links WHERE owner=$1 AND expires>clock_timestamp() ORDER BY created DESC',[owner])).rows)
    },
    async revokeLinks(token,id) {
      return ownLinks(token,async(db,owner)=>{
        await db.query('DELETE FROM bubbleprint_links WHERE owner=$1 AND ($2::text IS NULL OR id=$2)',[owner,id??null])
      })
    },
    async fetchLink(id) {
      requireLinks()
      const {rows:[link]} = await pool.query(
        'SELECT ciphertext FROM bubbleprint_links WHERE id=$1 AND expires>clock_timestamp()',[id])
      if (!link) throw new Failure(404,'link_unavailable')
      return link.ciphertext.toString('base64url')
    },
    async practiceChallenge(keyId) {
      const challenge=secret()
      const {rows:[result]}=await pool.query(`INSERT INTO practice_challenges(digest,key_tag)
        VALUES ($1,$2) RETURNING EXISTS(SELECT FROM practice_keys WHERE tag=$2
          AND expires>clock_timestamp()) AS registered`,[digest(challenge),practiceTag(keyId)])
      return {challenge,registered:result.registered}
    },
    async consumePracticeChallenge(keyId,challenge) {
      // Consume before expensive verification, even when the proof is bad.
      const {rows:[row]}=await pool.query(`WITH used AS (
        DELETE FROM practice_challenges WHERE digest=$1 AND key_tag=$2 AND expires>clock_timestamp()
        RETURNING key_tag
      ) SELECT public_key,sign_count,build FROM used LEFT JOIN practice_keys
        ON tag=key_tag AND expires>clock_timestamp()`,[digest(challenge),practiceTag(keyId)])
      if(!row)throw new Failure(409,'practice_challenge')
      if(row.public_key)return {publicKey:row.public_key,signCount:Number(row.sign_count),build:row.build}
    },
    // The provider is contacted only after the new counter and all four
    // spending limits commit together. Race losers never reach the provider.
    async reservePractice(install,address,proof) {
      const cap=limits.practice
      if(!Number.isSafeInteger(cap)||cap<1)throw new Failure(404,'practice_unavailable')
      await transaction(pool,async db=>{
        const {rows:[{day}]}=await db.query("SELECT (now() AT TIME ZONE 'UTC')::date::text AS day")
        if(!proof)throw new Failure(403,'practice_proof')
        const params=[practiceTag(install),proof.publicKey,proof.signCount,proof.build]
        const saved=proof.register
          ? await db.query(`INSERT INTO practice_keys(tag,public_key,sign_count,build)
              VALUES ($1,$2,$3,$4) ON CONFLICT(tag) DO UPDATE SET
              public_key=$2,sign_count=$3,build=$4,expires=now()+interval '30 days'
              WHERE practice_keys.expires<=clock_timestamp()`,params)
          : await db.query(`UPDATE practice_keys SET sign_count=$3,build=$4,expires=now()+interval '30 days'
              WHERE tag=$1 AND public_key=$2 AND sign_count<$3
              AND expires>clock_timestamp()`,params)
        if(!saved.rowCount)throw new Failure(403,'practice_proof')
        for (const [bucket,id,max,ttl] of [
          ['install',install,12,30], ['source',day+'/'+address,120,2], ['total',day,cap,2]
        ]){
          const {rowCount}=await db.query(
            'INSERT INTO practice_budget(tag,expires,attempts) VALUES ($1,now()+make_interval(days=>$2),1) '+
            'ON CONFLICT(tag) DO UPDATE SET attempts=practice_budget.attempts+1 WHERE practice_budget.attempts<$3',
            [keyed('practice:'+bucket+':',id),ttl,max])
          if(!rowCount)throw new Failure(429,'practice_limit')
        }
        const global=await db.query(
          'INSERT INTO daily_budget(day,requests) VALUES ($1,1) ON CONFLICT(day) DO UPDATE '+
          'SET requests=daily_budget.requests+1 WHERE daily_budget.requests<$2',[day,limits.freeGlobal ?? limits.global])
        if(!global.rowCount)throw new Failure(503,'capacity')
      })
    },
    async admitLogin(address,limit) {
      // The writer supplies one UTC minute for all replicas. Keep raw addresses
      // out of SQL parameters and rotate the stored tag on every boundary.
      const {rowCount} = await pool.query(`WITH tick AS (
        SELECT floor(extract(epoch FROM statement_timestamp())/60)::bigint AS minute
      ) INSERT INTO login_windows(minute,source_tag,attempts)
        SELECT minute,sha256($1::bytea || int8send(minute)),1 FROM tick
        ON CONFLICT (minute,source_tag) DO UPDATE SET attempts=login_windows.attempts+1
        WHERE login_windows.attempts<$2`,[keyed('login-source:v1:',address),limit])
      if (!rowCount) throw new Failure(429,'slow_down')
    },
    async challenge() {
      const nonce = secret()
      await pool.query('INSERT INTO challenges(digest) VALUES ($1)',[digest(nonce)])
      return nonce
    },
    async consume(nonce) {
      const {rowCount} = await pool.query('DELETE FROM challenges WHERE digest=$1 AND expires>now()',[digest(nonce)])
      if (!rowCount) throw new Failure(401,'invalid_challenge')
    },
    async revoked({subject,occurredAt}) {
      // Preserve a newer authorization, never its predecessor's sessions.
      // Serialize with sign-in and deletion before deciding what to retire.
      await transaction(pool,async db => {
        const {rows:[user]} = await db.query(`SELECT id,authorized_at<=$2 AS revoked
          FROM accounts WHERE subject=$1 FOR UPDATE`,[keyed('subject:',subject),occurredAt])
        if (!user) return
        if (user.revoked) {
          if (billing) await billing.forget(db,user.id,seal)
          await db.query('DELETE FROM accounts WHERE id=$1',[user.id])
        } else {
          await db.query('DELETE FROM sessions WHERE account=$1 AND (issued_at IS NULL OR issued_at<=$2)',
            [user.id,occurredAt])
        }
      })
    },
    async signIn({subject,refreshToken}) {
      const hash = keyed('subject:',subject)
      // Stable opaque appAccountToken lets the same Apple user restore after deleting their account.
      const id = keyed('store:',subject).subarray(0,16)
      id[6] = 0x40 | (id[6]&15)
      id[8] = 0x80 | (id[8]&63)
      const token = secret()
      await transaction(pool, async db => {
        await db.query(`INSERT INTO accounts(id,subject,encrypted_refresh) VALUES ($1,$2,$3)
          ON CONFLICT(subject) DO UPDATE SET encrypted_refresh=EXCLUDED.encrypted_refresh,authorized_at=now(),verified_at=now()`,
          [id.toString('hex'),hash,seal(refreshToken,hash)])
        // The upsert serializes this subject with deletion. Check in a new
        // statement so a login waiting behind DELETE sees the committed job.
        // Never install a fresh session while an old revocation can race it.
        const pending = await db.query('SELECT 1 FROM pending_revocations WHERE subject=$1',[hash])
        if (pending.rowCount) throw new Failure(503,'temporarily_unavailable')
        if (billing) await billing.register(db,id.toString('hex'))
        await db.query('INSERT INTO sessions(account,digest) VALUES ($1,$2)',[id.toString('hex'),digest(token)])
      })
      return token
    },
    async account(token, refreshIdentity) {
      const current = await account(pool,token)
      if (!current.due) return current
      // Share verification within this service, never the caller's authorization.
      const key = current.incarnation
      if (!checks.has(key)) {
        checks.set(key,verifyGrant(current,refreshIdentity).finally(()=>checks.delete(key)))
      }
      await checks.get(key)
      const latest = await account(pool,token)
      if (latest.due) throw new Failure(503,'temporarily_unavailable')
      return latest
    },
    async status(token) {
      const {observed,budget,...info} = await allowance(pool,await account(pool,token))
      return info
    },
    async logout(token) { await pool.query('DELETE FROM sessions WHERE digest=$1',[digest(token)]) },
    async remove(token,revoke,onCommitted) {
      const job = await transaction(pool,async db => {
        const {id} = await account(db,token,true)
        await lockSession(db,token,id)
        if (billing) await billing.forget(db,id,seal)
        const {rows:[queued]} = await db.query(`WITH erased AS (
            DELETE FROM accounts WHERE id=$1 RETURNING subject,encrypted_refresh
          ) INSERT INTO pending_revocations(subject,encrypted_refresh)
          SELECT subject,encrypted_refresh FROM erased RETURNING subject,encrypted_refresh,attempt`,[id])
        return queued
      })
      // The response can finish immediately. Keep the first attempt inside
      // the route's shutdown barrier, with no checked-out database connection.
      onCommitted?.()
      return deliverRevocation(job,revoke)
    },
    async retryBillingErasures(erase) {
      if (!billing) throw Error('A separate sandbox is required')
      return billing.retryErasures(erase,open)
    },
    async retryRevocations(revoke) {
      // Expire only outside a lease. An interrupted or failed attempt backs
      // off for 1, 2, 4, ... minutes, capped at an hour, across all replicas.
      const {rowCount:expired} = await pool.query(`DELETE FROM pending_revocations
        WHERE retry_at<=statement_timestamp() AND queued_at<=statement_timestamp()-interval '7 days'`)
      const {rows} = await pool.query(`WITH due AS (
          SELECT subject FROM pending_revocations WHERE retry_at<=statement_timestamp()
            AND queued_at>statement_timestamp()-interval '7 days'
          ORDER BY retry_at LIMIT 4 FOR UPDATE SKIP LOCKED
        ) UPDATE pending_revocations p SET attempt=attempt+1,
            retry_at=clock_timestamp()+least(60,1 << least(attempt,6))*interval '1 minute'
          FROM due WHERE p.subject=due.subject
          RETURNING p.subject,p.encrypted_refresh,p.attempt`)
      const results = await Promise.all(rows.map(job=>deliverRevocation(job,revoke)))
      return {expired,deferred:results.filter(done=>!done).length,completed:results.filter(Boolean).length}
    },
    async beginSubscriptionCheck({id,incarnation}) {
      if (limits.salesEnabled !== true) throw new Failure(403,'store_closed')
      // Serialize only the allocation. Release the connection before calling Apple.
      const {rows} = await pool.query(`UPDATE accounts SET subscription_attempt=subscription_attempt+1
        WHERE id=$1 AND incarnation=$2 RETURNING subscription_attempt AS attempt,clock_timestamp() AS checked`,
        [id,incarnation])
      return allowed(rows[0])
    },
    async subscription({id,incarnation}, {originalID,expiresAt}, {attempt,checked}, {refresh=false}={}) {
      if (limits.salesEnabled !== true) throw new Failure(403,'store_closed')
      // Polling can only update the chain still on file. A restore may
      // switch chains only with verified, unexpired time, never an old refund.
      const {rowCount} = await pool.query(`UPDATE accounts SET original_id=$2,paid_until=$3,checked_at=$4,
          subscription_applied=$7
        WHERE id=$1 AND incarnation=$5 AND subscription_applied<$7 AND $7<=subscription_attempt
          AND (original_id=$2 OR (NOT $6::boolean AND (original_id IS NULL OR $3>clock_timestamp())))`,
        [id,originalID,expiresAt,checked,incarnation,refresh,attempt])
      if (rowCount || refresh) return
      // An inactive restore of a different purchase may have finished first.
      // Check the old proof again before granting time. It could have been
      // refunded while the account switched between purchases.
      const other = await pool.query(`SELECT 1 FROM accounts WHERE id=$1 AND incarnation=$2
        AND original_id<>$3 AND paid_until<=clock_timestamp() AND $4::timestamptz>clock_timestamp()
        AND subscription_applied>$5`,[id,incarnation,originalID,expiresAt,attempt])
      if (other.rowCount) return 'recheck'
    },
    async reserve(token, request, kind, signal, refresh) {
      const attempt = canRefresh=>transaction(pool,async db => {
        const user = await account(db,token,true)
        const available = await allowance(db,user,kind,canRefresh)
        if (!available) return null
        const {observed,budget,...info} = available
        const {rowCount} = await db.query(`INSERT INTO usage(account,request,kind,started,pending)
          VALUES ($1,$2,$3,$4,true) ON CONFLICT DO NOTHING`,[user.id,request,kind,observed])
        if (!rowCount) throw new Failure(409,'duplicate')
        if (info.burst >= 24) throw new Failure(429,'slow_down')
        if (!info.remaining[kind]) {
          if (info.held[kind]) throw new Failure(429,'allowance_pending')
          // Use the UTC boundary from this allowance snapshot, even if the
          // transaction rolls back on the other side of midnight.
          throw Object.assign(new Failure(429,'daily_limit'),{reset:info.reset})
        }
        const result = await db.query(`INSERT INTO daily_budget(day,requests)
          VALUES (($2::timestamptz AT TIME ZONE 'UTC')::date,1) ON CONFLICT(day) DO UPDATE
          SET requests=daily_budget.requests+1 WHERE daily_budget.requests<$1`,[budget,observed])
        if (!result.rowCount) throw new Failure(503,'capacity')
        // A logout while waiting for the global budget rolls back both counters.
        await lockSession(db,token,user.id)
        signal?.throwIfAborted()
        info.remaining[kind]--
        info.held[kind]++
        return info
      })
      const result = await attempt(Boolean(refresh))
      if (result !== null) return result
      signal?.throwIfAborted()
      await refresh()
      signal?.throwIfAborted()
      // Always recheck session, deadlines, competing charges and daily
      // rollover. Never replay a failed transaction or a committed charge.
      return attempt(false)
    },
    async complete({id,incarnation},request) {
      // Only a live reservation can settle. A delayed worker must not
      // reactivate a charge already released after a crash or deletion.
      return settle(pool,`UPDATE usage SET pending=false WHERE account=$1 AND request=$2
        AND pending AND started>statement_timestamp()-interval '2 minutes'
        AND EXISTS(SELECT FROM accounts WHERE id=$1 AND incarnation=$3)`,[id,request,incarnation])
    },
    async refund({id,incarnation},request) {
      // Keep the duplicate and service-wide guards even when the provider failed.
      return settle(pool,`UPDATE usage SET pending=false,billable=false WHERE account=$1 AND request=$2 AND pending
        AND EXISTS(SELECT FROM accounts WHERE id=$1 AND incarnation=$3)`,[id,request,incarnation])
    },
    async ready() {
      await pool.query('SELECT 1 FROM accounts LIMIT 1')
    },
    async clean() {
      if (billing) await billing.clean()
      if (linksEnabled) await pool.query('DELETE FROM bubbleprint_links WHERE expires<=now()')
      // Retention applies even if the operator switches sponsorship off.
      await pool.query(`DELETE FROM practice_challenges WHERE expires<=now();
        DELETE FROM practice_keys WHERE expires<=now();
        DELETE FROM practice_budget WHERE expires<=now()`)
      await pool.query(`DELETE FROM challenges WHERE expires<=now();
        DELETE FROM login_windows WHERE minute<floor(extract(epoch FROM statement_timestamp())/60)::bigint;
        DELETE FROM sessions WHERE expires<=now();
        UPDATE usage SET pending=false,billable=false WHERE pending AND started<=now()-interval '2 minutes';
        DELETE FROM usage WHERE started<now()-interval '48 hours';
        DELETE FROM daily_budget WHERE day<(now() AT TIME ZONE 'UTC')::date-30`)
    }
  }
}
