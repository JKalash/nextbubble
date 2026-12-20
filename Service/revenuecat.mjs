import {createHash,randomUUID,timingSafeEqual} from 'node:crypto'
import {setTimeout as delay} from 'node:timers/promises'
import {Failure,requireInput} from './ai.mjs'
import {erasurePacing,providerBudget,revenueCatProvider} from './revenuecat-provider.mjs'

const digest = value=>createHash('sha256').update(value).digest()
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
const unavailable = ()=>new Failure(503,'temporarily_unavailable')

// Only an explicitly configured billing process loads this module. Neither a
// client header nor a webhook can select a project, API URL or billing environment.
export function revenueCatConfig(env) {
  const mode = env.NB_BILLING
  const isSandbox = mode === 'revenuecat-sandbox'
  const isProduction = mode === 'revenuecat-production'
  if ((!isSandbox && !isProduction) || env.NB_STAGE !== 'global' ||
      env.APPLE_PRODUCT_ID !== undefined || Object.keys(env).some(k=>k.startsWith('APPLE_STORE_'))) {
    throw Error('RevenueCat requires global billing without direct Apple billing')
  }
  function field(key, pattern) {
    const value = env['REVENUECAT_'+key]
    if (typeof value !== 'string' || !pattern.test(value)) throw Error('Invalid REVENUECAT_'+key)
    return value
  }
  const projectID = field('PROJECT_ID',/^proj[A-Za-z0-9]{4,80}$/)
  const appID = field('APP_ID',/^app[A-Za-z0-9]{4,80}$/)
  const entitlementID = field('ENTITLEMENT_ID',/^entl[A-Za-z0-9]{4,80}$/)
  const apiKey = field('SECRET_KEY',/^sk_[A-Za-z0-9_-]{20,250}$/)
  const webhookKey = field('WEBHOOK_SECRET',/^[A-Za-z0-9_-]{32,160}$/)
  if (apiKey === webhookKey) throw Error('Use independent RevenueCat secrets')
  const customerCeiling=env.REVENUECAT_CUSTOMER_RPM===undefined ? 480 :
    Number(field('CUSTOMER_RPM',/^[1-9][0-9]{0,4}$/))
  if (customerCeiling>24000) throw Error('Invalid REVENUECAT_CUSTOMER_RPM')
  const products = {}
  const candidatePlans = isSandbox ? ['monthly','annual','weekly'] : ['weekly','monthly','annual']
  for (const plan of candidatePlans) {
    const key = plan.toUpperCase()
    const hasSKU = env['REVENUECAT_'+key+'_SKU'] !== undefined
    const hasProd = env['REVENUECAT_'+key+'_PRODUCT_ID'] !== undefined
    const requiredInSandbox = isSandbox && (plan === 'monthly' || plan === 'annual')
    if (!requiredInSandbox && !hasSKU && !hasProd) continue
    const sku = field(key+'_SKU',/^[a-zA-Z0-9_.-]{1,100}$/)
    const product = field(key+'_PRODUCT_ID',/^prod[A-Za-z0-9]{4,80}$/)
    if (products[product] || Object.values(products).some(p=>p.sku===sku)) throw Error('Duplicate RevenueCat product')
    products[product]={sku,plan}
  }
  if (!Object.keys(products).length) throw Error('Configure at least one RevenueCat product')
  const environment = isProduction ? 'production' : 'sandbox'
  // Apple App Review tests App Store production binaries using Sandbox receipts.
  const allowSandboxReview = isProduction && env.REVENUECAT_ALLOW_SANDBOX_REVIEW === '1'
  return {mode,environment,allowSandboxReview,projectID,appID,entitlementID,products,apiKey,webhookKey,customerCeiling}
}

export const sandboxConfig = revenueCatConfig

export function sandboxBilling(pool, config, lookup) {
  const budget=providerBudget(pool,config.customerCeiling)
  if (lookup===undefined) lookup=revenueCatProvider(config,fetch,budget)
  const {projectID,appID,entitlementID,products} = config
  const mode = config.mode ?? 'revenuecat-sandbox'
  const isProduction = mode === 'revenuecat-production'
  const allowSandboxReview = isProduction && config.allowSandboxReview === true
  const authorization = digest('Bearer '+config.webhookKey)
  // Distinct from the fixed-length Apple subject used by the same vault.
  const erasureContext=job=>Buffer.from('qa-erasure-v1:'+projectID+':'+appID+':'+job)
  // Allocate a strictly ordered attempt before network I/O. A slower response
  // cannot undo a later completed verification (e.g. refund or transfer).
  async function check({customer,profile,periodic=false}, signal) {
    // Update and claim work atomically. The second replica re-evaluates the
    // cooldown after acquiring the row lock. No lock is held for network I/O.
    // Avoid starting a discretionary cooldown that would straddle expiry.
    // Once either deadline passes, a check can unblock a paid request.
    const {rows:[owner]} = await pool.query(`UPDATE rc_access
      SET attempt=attempt+1, attempted_at=clock_timestamp(), connected=true, checking=true
      WHERE (profile=$1 OR customer=$2) AND
        (NOT $3::boolean OR (attempted_at < statement_timestamp()-interval '15 seconds' AND
          (renewal_retry_until > statement_timestamp() OR
            (subscription IS NOT NULL AND least(expires_at,checked_at+interval '5 minutes')-clock_timestamp()
              NOT BETWEEN interval '0 seconds' AND interval '15 seconds'
              AND (checked_at < statement_timestamp()-interval '2 minutes'
                OR (expires_at<=statement_timestamp() AND checked_at<expires_at))))))
      RETURNING customer,attempt,attempted_at,
        subscription IS NOT NULL AND least(expires_at,checked_at+interval '5 minutes') > attempted_at AS current_grant`,[profile,customer,periodic])
    if (!owner) {
      if (profile && !periodic) throw unavailable()
      return false
    }
    try {
      const priority=!periodic ? 'interactive' : owner.current_grant ? 'background' : 'required'
      await verify(owner,signal,priority,{allowRenewalRetry:profile !== undefined})
      return true
    } catch (error) {
      // Do not clear the flag for a newer restore or webhook. A failed
      // attempt must not prevent an older valid response from applying.
      await pool.query('UPDATE rc_access SET checking=false WHERE customer=$1 AND attempt=$2',
        [owner.customer,owner.attempt])
      throw error
    }
  }

  async function verify(owner,signal,priority,{allowRenewalRetry}) {
    const {customer}=owner
    const verified = await lookup(customer,signal,priority)
    signal.throwIfAborted()
    if (verified === undefined) throw unavailable()
    // RevenueCat may still list the old period just after renewal. Clear
    // access immediately. Both automatic and explicit account checks can
    // see the same missing renewal. Keep retries tied to the original expiry
    // regardless of request priority. Webhook reconciliation supersedes it.
    await pool.query(`UPDATE rc_access SET subscription=$2, plan=$3, period=$4, renews=$5,
        renewal_retry_until=CASE WHEN $9 AND $2::text IS NULL THEN
          CASE WHEN renewal_retry_until > statement_timestamp() THEN renewal_retry_until
               WHEN renews AND expires_at <= statement_timestamp()
                 AND expires_at > statement_timestamp()-interval '60 seconds'
               THEN expires_at+interval '60 seconds' END END,
        expires_at=$6, checked_at=$7, applied=$8, checking=checking AND attempt>$8
      WHERE customer=$1 AND applied<$8 AND attempt>=$8`,
      [customer,verified?.subscriptionID,verified?.plan,verified?.period,verified?.renews,
       verified?.expiresAt,owner.attempted_at,owner.attempt,allowRenewalRetry])
  }

  // Concurrent GETs and use requests can join a stale check on another
  // worker. Don't wait on a background refresh of a still-valid grant.
  async function joinExpiredCheck(profile,signal) {
    for (let ms=25; ; ms=Math.min(ms*2,400)) {
      signal.throwIfAborted()
      const {rowCount}=await pool.query(`SELECT 1 FROM rc_access WHERE profile=$1 AND checking
        AND attempted_at > statement_timestamp()-interval '8 seconds'
        AND (renewal_retry_until > statement_timestamp() OR
          (subscription IS NOT NULL AND least(expires_at,checked_at+interval '5 minutes')<=statement_timestamp()))`,[profile])
      if (!rowCount) return
      await delay(ms,undefined,{signal})
    }
  }

  return {
    mode,
    drainProviderCounters:budget.drainCounters,
    binding:[mode,projectID,appID,entitlementID,products],
    async bind() {
      const {rows:[row]} = await pool.query(`SELECT NOT EXISTS (
        SELECT FROM unnest(ARRAY['rc_access','rc_events','rc_erasures']) AS x(rel)
        CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE']) AS y(priv)
        WHERE NOT has_table_privilege(rel,priv)) AS ready`)
      if (!row.ready) throw Error('Missing billing grants')
      const limits=await pool.query(`SELECT domain,scheduled_until,paused_until FROM rc_limits
        WHERE has_table_privilege('rc_limits','UPDATE')`)
      if (limits.rowCount!==2) throw Error('Missing RevenueCat rate limits')
      await pool.query('SELECT profile,customer,connected,subscription,plan,period,renews,expires_at,checked_at,attempted_at,attempt,applied,checking,renewal_retry_until FROM rc_access LIMIT 0')
      await pool.query('SELECT digest,lease,complete,expires_at FROM rc_events LIMIT 0')
      await pool.query('SELECT job,sealed,created_at,retry_at,attempt,state FROM rc_erasures LIMIT 0')
    },
    async register(db,id) {
      await db.query(`INSERT INTO rc_access(profile) SELECT incarnation FROM accounts WHERE id=$1
        ON CONFLICT (profile) DO NOTHING`,[id])
    },
    // Called with the account locked, before either deletion path cascades.
    // Wait for a racing connect, then read the committed flag under lock.
    async forget(db,id,seal) {
      const {rows:[row]}=await db.query(`SELECT customer,connected FROM rc_access
        WHERE profile=(SELECT incarnation FROM accounts WHERE id=$1) FOR UPDATE`,[id])
      if (!row) throw unavailable()
      if (!row.connected) return
      const job=randomUUID()
      await db.query('INSERT INTO rc_erasures(job,sealed) VALUES ($1,$2)',
        [job,seal(row.customer,erasureContext(job))])
    },
    // The standalone operator process supplies the privileged adapter.
    // Claim a bounded batch. No database lock is held during provider calls.
    async retryErasures(erase,open) {
      const {rows}=await pool.query(`WITH due AS (
        SELECT job FROM rc_erasures WHERE state<>'review' AND retry_at<=statement_timestamp()
          AND created_at>statement_timestamp()-interval '7 days'
        ORDER BY retry_at LIMIT $1 FOR UPDATE SKIP LOCKED
      ) UPDATE rc_erasures e SET attempt=attempt+1,
        retry_at=clock_timestamp()+least(60,1 << least(attempt,6))*interval '1 minute'
        FROM due WHERE e.job=due.job RETURNING e.job,sealed,attempt,state`,
        [erasurePacing(config.customerCeiling).batch])
      const result={confirmed:0,waiting:0,review:0,deferred:0}
      await Promise.all(rows.map(async row=>{
        const claim=[row.job,row.attempt]
        try {
          const customer=open(row.sealed,erasureContext(row.job))
          if (!uuid.test(customer)) throw unavailable()
          const {rowCount}=await pool.query('SELECT 1 FROM rc_access WHERE customer=$1',[customer])
          const status=rowCount ? 'review' : await erase(customer,row.state==='queued',AbortSignal.timeout(12000))
          if (status==='missing') {
            const done=await pool.query('DELETE FROM rc_erasures WHERE job=$1 AND attempt=$2',claim)
            result.confirmed+=done.rowCount
          } else if (status==='review' || status==='queued') {
            const saved=await pool.query('UPDATE rc_erasures SET state=$3 WHERE job=$1 AND attempt=$2',[...claim,status])
            result[status==='queued' ? 'waiting' : 'review']+=saved.rowCount
          } else throw unavailable()
        } catch { result.deferred++ }
      }))
      return result
    },
    async connect(profile) {
      // A purchase from a different device may have arrived after the
      // account screen loaded. Even a stale grant requires reconciliation.
      const {rows:[row]} = await pool.query(`UPDATE rc_access SET connected=true WHERE profile=$1
        RETURNING customer,subscription IS NOT NULL OR coalesce(renewal_retry_until > statement_timestamp(),false) AS known`,[profile])
      if (!row) throw unavailable()
      const sku=plan=>Object.values(products).find(item=>item.plan===plan)?.sku
      const weeklySKU=sku('weekly'), monthlySKU=sku('monthly'), annualSKU=sku('annual')
      return {billingCustomerID:row.customer,knownPurchase:row.known,
        ...(weeklySKU && {weeklySKU}), ...(monthlySKU && {monthlySKU}), ...(annualSKU && {annualSKU})}
    },
    async access(db,profile) {
      // Expose the same deadline the server enforces. Reading a cached grant
      // again must never give the client another five minutes of apparent access.
      const {rows:[row]} = await db.query(`SELECT *, known AND verified_until > statement_timestamp() AS active
        FROM (SELECT customer,plan,period,renews,expires_at,subscription IS NOT NULL AS known,
          renewal_retry_until > statement_timestamp() AS retrying,
          least(expires_at,checked_at+interval '5 minutes') AS verified_until
          FROM rc_access WHERE profile=$1) snapshot`,[profile])
      if (!row) throw unavailable()
      const {customer,plan,period,renews,expires_at:expiresAt,verified_until:verifiedUntil} = row
      const {active} = row
      return {billingCustomerID:customer, billingVerificationPending:row.retrying || row.known && !active ? true : undefined,
        revenueCat:active ? {plan,period,renews,expiresAt,verifiedUntil} : undefined}
    },
    async refresh(profile,explicit=false) {
      // No request to RevenueCat for ordinary free users. Recheck previously
      // verified subscriptions periodically and on crossing a renewal.
      const timeout=AbortSignal.timeout(8000)
      if (!await check({profile,periodic:!explicit},timeout)) await joinExpiredCheck(profile,timeout)
    },
    async verifyAllowance(profile, signal) {
      // The owner must finish a shared check even if its own client leaves.
      // The reservation path checks cancellation again before spending.
      const timeout=AbortSignal.timeout(8000)
      if (await check({profile,periodic:true},timeout)) return
      const deadline=AbortSignal.any([signal,timeout])
      await joinExpiredCheck(profile,deadline)
    },
    authenticate(header) {
      if (typeof header!=='string' || !timingSafeEqual(authorization,digest(header))) {
        throw new Failure(401,'invalid_notification')
      }
    },
    async event({api_version,event}) {
      const validEnv = isProduction
        ? (event?.environment === 'PRODUCTION' || (allowSandboxReview && event?.environment === 'SANDBOX'))
        : event?.environment === 'SANDBOX'
      requireInput(api_version==='1.0' && event && typeof event.id==='string' && event.id.length>0 &&
        event.id.length<=255 && event.app_id===appID && validEnv &&
        typeof event.type==='string' && event.type.length>0)
      if (event.type==='TEST') return
      // A transfer can affect both profiles. Verify the outgoing account
      // first. The unique subscription constraint prevents double delivery.
      const ids = event.type==='TRANSFER'
        ? [event.transferred_from,event.transferred_to]
        : [[event.app_user_id],event.aliases ?? [],[event.original_app_user_id].filter(Boolean)]
      requireInput(ids.every(list=>Array.isArray(list) && list.length<=32 &&
        list.every(value=>typeof value==='string' && value.length<=1500)))
      const customers = [...new Set(ids.flat().filter(id=>uuid.test(id)))]
      if (!customers.length) return
      const hash = digest(event.id)
      const {rows:[job]} = await pool.query(`INSERT INTO rc_events(digest) VALUES ($1)
        ON CONFLICT (digest) DO UPDATE SET lease=EXCLUDED.lease, complete=false, expires_at=EXCLUDED.expires_at
        WHERE rc_events.expires_at <= clock_timestamp() RETURNING lease`,[hash])
      if (!job) {
        const {rows:[prior]} = await pool.query('SELECT complete FROM rc_events WHERE digest=$1',[hash])
        if (prior?.complete) return
        throw unavailable()
      }
      const claim=[hash,job.lease]
      try {
        const signal=AbortSignal.timeout(12000)
        for (const customer of customers) {
          signal.throwIfAborted()
          await check({customer},signal)
        }
        const {rowCount}=await pool.query(`UPDATE rc_events SET complete=true,
          expires_at=clock_timestamp()+interval '7 days' WHERE digest=$1 AND lease=$2`,claim)
        if (!rowCount) throw unavailable()
      } catch {
        await pool.query('DELETE FROM rc_events WHERE digest=$1 AND lease=$2 AND NOT complete',claim)
        throw unavailable()
      }
    },
    async clean() {
      await pool.query('DELETE FROM rc_events WHERE expires_at<=statement_timestamp()')
      const {rowCount}=await pool.query(`DELETE FROM rc_erasures
        WHERE created_at<=statement_timestamp()-interval '7 days' AND retry_at<=statement_timestamp()`)
      if (rowCount) console.log(JSON.stringify({billing_erasure_expired:rowCount}))
    }
  }
}
