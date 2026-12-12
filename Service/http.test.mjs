import assert from 'node:assert/strict'
import { test } from 'node:test'
import { createHash,randomBytes,randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { once } from 'node:events'
import { setTimeout as pause } from 'node:timers/promises'
import pg from 'pg'
import { api } from './http.mjs'
import { store } from './store.mjs'

const socket = process.env.NB_TEST_SOCKET
test('HTTP and real Postgres with synthetic Apple and AI services',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool = new pg.Pool({host:socket,database:'postgres',max:12})
  t.after(()=>pool.end())
  await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
  const free = {reply:3,guidance:1,translation:4}
  const plus = {reply:100,guidance:10,translation:100}
  const limits = {free,plus,global:100000,salesEnabled:true}
  const master = randomBytes(32)
  const db = store(pool,master,limits)
  const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
  await t.test('database binding survives restarts and rejects changed identity settings',async()=>{
    const wrong = store(pool,randomBytes(32),limits)
    const race = await Promise.allSettled([db.bind(binding),wrong.bind(binding)])
    assert.equal(race.filter(r=>r.status==='fulfilled').length,1)
    assert.equal(race.find(r=>r.status==='rejected').reason.message,'Database binding mismatch')
    // Reset this empty, disposable fixture as its owner.
    await pool.query('TRUNCATE service_binding')
    await Promise.all([db.bind(binding),db.bind(binding)])
    await assert.rejects(wrong.bind(binding),/binding mismatch/)
    for (const change of [{stage:'global'},{team:'another'},{bundle:'org.example.other'}]) {
      await assert.rejects(db.bind({...binding,...change}),/binding mismatch/)
    }
    await db.bind(binding)
  })
  await t.test('startup requires the session migration and accepts its idempotent reapplication',async()=>{
    const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
    await pool.query('ALTER TABLE sessions DROP COLUMN issued_at')
    await assert.rejects(db.bind(binding),{code:'42703'})
    await pool.query(schema)
    await pool.query(schema)
    await db.bind(binding)
  })
  let delay = 0, inFlight = 0, peak = 0
  let calls = 0, revoked = '', broken = false
  let invalid = false
  let repeated = false
  let accountID
  let verified = 0, outage = false
  const identity = {
    refreshIdentity:async value=>{
      assert.equal(value,'fake-refresh')
      verified++
      if (outage) throw Object.assign(new Error('synthetic outage'),{retryable:true})
      return 'daily-user'
    },
    verifyNotification:async ({payload})=>{
      if (payload === 'bad') throw Error()
      return {subject:'event-user',occurredAt:new Date(payload === 'old' ? 0 : Date.now()+100)}
    },
    signIn:async({code})=>({subject:code,refreshToken:'fake-refresh'}),
    revoke:async value=>{revoked=value},
    subscription:async input=>{
      if (input.transaction === 'pending') throw Object.assign(new Error('private order'),{retryable:true})
      if (input.transaction !== 'verified' || input.accountID!==accountID) throw Error()
      return {originalID:'synthetic-store-id',expiresAt:new Date(Date.now()+3600000)}
    },
    refreshSubscription:async()=>({originalID:'synthetic-store-id',expiresAt:new Date(0)})
  }
  const generate = async body=>{
    calls++
    if (delay) {
      inFlight++
      peak = Math.max(peak,inFlight)
      await pause(delay)
      inFlight--
    }
    if (broken) throw Error('private upstream error')
    if (body.stream) {
      const prefix = 'data: {"choices":[{"delta":{"content":"café ?"}}],"model":"private"}\r\n\r\n'
      return new Response(prefix + (invalid ? 'data: [DONE]\n\n' :
        'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'))
    }
    const options = repeated ? ['let me check','Me: LET ME CHECK!','no thanks'] :
      ['let me check','sounds good if i can make it','no thanks']
    const replies = options.map((reply,i)=>({style:['Check','Interested','Decline'][i],reply,meaning:''}))
    const content = invalid ? '{}' : JSON.stringify({read:'Coffee?',next_move:'Check',replies})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  const server = api({db,identity,generate,productID:'example.plus',plus})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>{server.close();server.closeAllConnections()})
  const base = 'http://127.0.0.1:'+server.address().port+'/v1/'
  function call(path,body,token,key=randomUUID(),method='POST') {
    return fetch(base+path,{method,headers:{'content-type':'application/json','idempotency-key':key,
      authorization:'Bearer '+token},body:JSON.stringify(body)})
  }
  assert.equal((await fetch(new URL('/ready',base))).status,200)
  const challenge = async()=> (await (await call('challenge')).json()).nonce
  const login = async code=>(await call('sign-in',{code,nonce:await challenge()})).json()
  const message = {kind:'reply',primary:'en',language:'en',history:[{speaker:'them',text:'coffee?'}]}
  const nonce = await challenge()
  const auth = {code:'fake-apple-subject',nonce}
  const {token,account} = await (await call('sign-in',auth)).json()
  accountID = account.appAccountToken
  assert.ok(accountID)
  assert.ok(account.accountID)
  assert.notEqual(account.accountID,accountID)
  await db.bind(binding)
  await t.test('never silently adopt an existing account database without a binding',async()=>{
    const {rows:[saved]} = await pool.query('DELETE FROM service_binding RETURNING tag')
    await assert.rejects(db.bind(binding),/binding mismatch/)
    await pool.query('INSERT INTO service_binding(tag) VALUES ($1)',[saved.tag])
    await db.bind(binding)
  })
  assert.equal((await call('sign-in',auth)).status,401)
  assert.equal((await call('assist',message)).status,401)
  assert.equal((await call('assist',{...message,model:'other'},token)).status,400)
  const first = randomUUID()
  assert.equal((await call('assist',message,token,first)).status,200)
  assert.equal((await call('assist',message,token,first)).status,409)
  const results = await Promise.all(Array.from({length:10},()=>call('assist',message,token)))
  assert.equal(results.filter(r=>r.ok).length,2)
  assert.equal(results.filter(r=>r.status===429).length,8)
  assert.equal(calls,3)
  assert.equal((await call('subscription',{transaction:'forged'},token)).status,422)
  await t.test('a temporary StoreKit failure leaves the account unchanged and permits retry',async()=>{
    const result = await call('subscription',{transaction:'pending'},token)
    assert.equal(result.status,503)
    assert.deepEqual(await result.json(),{error:'temporarily_unavailable'})
    assert.equal((await db.status(token)).paid,false)
  })
  const purchased = await (await call('subscription',{transaction:'verified'},token)).json()
  assert.equal(purchased.paid,true)
  assert.equal(purchased.remaining.reply,97)
  // A restored pilot database may contain old paid timestamps. A closed
  // service must not use them to grant capacity or accept store transactions.
  const closed = store(pool,master,{...limits,salesEnabled:false})
  assert.equal((await closed.status(token)).paid,false)
  assert.equal((await closed.status(token)).remaining.reply,0)
  await assert.rejects(closed.reserve(token,randomUUID(),'reply'),/daily_limit/)
  const pilot = api({db:closed,identity,generate,plus})
  pilot.listen(0,'127.0.0.1')
  await once(pilot,'listening')
  try {
    const url = 'http://127.0.0.1:'+pilot.address().port+'/v1/subscription'
    const profile = await (await fetch(url.replace('subscription','account'),{headers:{authorization:'Bearer '+token}})).json()
    assert.equal(profile.accountID,account.accountID)
    assert.equal(Object.hasOwn(profile,'appAccountToken'),false)
    const result = await fetch(url,{method:'POST',headers:{authorization:'Bearer '+token}})
    assert.equal(result.status,403)
    assert.equal((await result.json()).error,'store_closed')
  } finally { pilot.close();pilot.closeAllConnections() }
  broken = true
  const failure = await call('assist',message,token)
  assert.equal(failure.status,503)
  assert.doesNotMatch(await failure.text(),/private/)
  assert.equal((await db.status(token)).remaining.reply,97)
  broken = false
  const translation = {kind:'translation',language:'fr',primary:'en',text:'coffee?'}
  const streamed = await (await call('assist',translation,token)).text()
  assert.match(streamed,/café .*[\s\S]*\[DONE\]/)
  assert.doesNotMatch(streamed,/private/)
  invalid = true
  const malformed = await call('assist',message,token)
  assert.equal(malformed.status,502)
  assert.equal((await db.status(token)).remaining.reply,97)
  await assert.rejects(async () => (await call('assist',translation,token)).text())
  assert.equal((await db.status(token)).remaining.translation,99)
  invalid = false
  await t.test('repeated suggestions never spend a reply or guidance allowance',async()=>{
    repeated = true
    try {
      const before = (await db.status(token)).remaining
      for (const kind of ['reply','guidance']) {
        const denied = await call('assist',{...message,kind},token)
        assert.equal(denied.status,502)
        assert.deepEqual(await denied.json(),{error:'repeated_choices'})
      }
      assert.deepEqual((await db.status(token)).remaining,before)
    } finally { repeated = false }
  })
  await pool.query("UPDATE accounts SET checked_at=now()-interval '7 hours'")
  assert.equal((await (await call('account',undefined,token,undefined,'GET')).json()).paid,false)
  const second = await login('second')
  assert.equal((await call('subscription',{transaction:'verified'},second.token)).status,422)
  assert.equal((await db.status(second.token)).remaining.reply,3)
  const encrypted = (await pool.query('SELECT encrypted_refresh FROM accounts')).rows[0].encrypted_refresh
  assert.equal(encrypted.includes('fake-refresh'),false)
  await t.test('fresh sign-in revalidates a quarantined subscription with no cached grant',async()=>{
    await pool.query('UPDATE accounts SET checked_at=NULL,paid_until=NULL WHERE id=$1',[accountID])
    const check = identity.refreshSubscription
    let probes = 0
    identity.refreshSubscription = async ({originalID,accountID:id})=>{
      assert.equal(id,accountID)
      assert.equal(originalID,'synthetic-store-id')
      if (++probes === 1) throw Error()
      return {originalID,expiresAt:new Date(Date.now()+3600000)}
    }
    assert.equal((await login(auth.code)).account.paid,false)
    const active = await login(auth.code)
    assert.equal(active.account.paid,true)
    assert.equal(active.account.remaining.reply,97)
    assert.equal(probes,2)
    identity.refreshSubscription = check
  })
  const previous = await db.account(token)
  const priorCheck = await db.beginSubscriptionCheck(previous)
  const sibling = await login(auth.code)
  assert.equal((await call('account',undefined,token,undefined,'DELETE')).status,200)
  assert.equal(revoked,'fake-refresh')
  await assert.rejects(db.status(sibling.token))
  assert.equal((await pool.query('SELECT count(*)::int AS n FROM usage')).rows[0].n,0)
  const replacement = await login(auth.code)
  await t.test('a recreated account gets a fresh device profile and keeps the original purchase token',()=>{
    assert.equal(sibling.account.accountID,account.accountID)
    assert.equal(replacement.account.appAccountToken,accountID)
    assert.notEqual(replacement.account.accountID,account.accountID)
  })
  await t.test('late verification and refunds cannot cross account deletion and recreation',async()=>{
    assert.notEqual((await db.account(replacement.token)).incarnation,previous.incarnation)
    await db.subscription(previous,{originalID:'old-purchase',expiresAt:new Date(Date.now()+3600000)},priorCheck)
    await assert.rejects(db.beginSubscriptionCheck(previous),{status:401})
    assert.equal((await db.account(replacement.token)).original_id,null)
    await db.reserve(replacement.token,first,'reply')
    await db.refund(previous,first)
    assert.equal((await db.status(replacement.token)).remaining.reply,2)
  })
  await call('logout',{},second.token)
  await assert.rejects(db.status(second.token))
  const daily = await login('daily-user')
  const aged = async user => pool.query("UPDATE accounts SET verified_at=now()-interval '25 hours' WHERE id=$1",[user.account.appAccountToken])
  await aged(daily)
  const requests = await Promise.all(Array.from({length:5},()=>call('account',undefined,daily.token,undefined,'GET')))
  assert.ok(requests.every(r=>r.ok))
  assert.equal(verified,1)
  await t.test('overdue Apple check blocks inference without spending or signing out during an outage',async()=>{
    await aged(daily)
    const before = calls
    outage = true
    const down = await call('assist',message,daily.token)
    assert.equal(down.status,503)
    assert.deepEqual(await down.json(),{error:'temporarily_unavailable'})
    assert.equal(calls,before)
    assert.equal((await call('account',undefined,daily.token,undefined,'GET')).status,503)
    outage = false
    const recovered = await call('account',undefined,daily.token,undefined,'GET')
    assert.equal(recovered.status,200)
    assert.equal((await recovered.json()).remaining.reply,free.reply)
    assert.equal(verified,4)
  })
  const changed = await login('wrong-subject')
  await aged(changed)
  assert.equal((await call('assist',message,changed.token)).status,401)
  await assert.rejects(db.status(changed.token))
  const events = await login('event-user')
  assert.equal((await call('apple-events',{payload:'bad'})).status,401)
  assert.equal((await call('apple-events',{payload:'old'})).status,200)
  await db.status(events.token)
  assert.equal((await call('apple-events',{payload:'new'})).status,200)
  await assert.rejects(db.status(events.token))
  await db.clean()
  const stats = server.drainCounters()
  assert.ok(stats.http_200 > 1)
  assert.equal(stats.http_409,1)
  assert.equal(stats.assist_incomplete,5)
  assert.doesNotMatch(JSON.stringify(stats),/coffee|subject|fake-refresh/)
  assert.equal(server.drainCounters().http_200,undefined)

  if (process.env.BENCH === '1') {
    const n = 10000
    const tokens = []
    const delivered = new Map()
    const budget = async()=> (await pool.query('SELECT sum(requests)::int AS n FROM daily_budget')).rows[0].n
    const priorBudget = await budget(), priorCalls = calls
    async function request(token) {
      const key = randomUUID()
      const response = await call('assist',message,token,key)
      if (response.ok) {
        const {choices} = await response.json()
        const {replies} = JSON.parse(choices[0].message.content)
        assert.deepEqual(replies.map(item=>item.reply),['let me check','sounds good if i can make it','no thanks'])
        delivered.set(key,token)
      }
      return response
    }
    const parallel = async (count,fn)=>{
      let cursor = 0
      await Promise.all(Array.from({length:32},async()=>{
        while (cursor<count) await fn(cursor++)
      }))
    }
    await parallel(n,async i=>tokens.push(await db.signIn({subject:'test-'+i,refreshToken:'synthetic'})))
    const times = []
    const start = performance.now()
    await parallel(n,async i=>{
      const before = performance.now()
      const response = await request(tokens[i])
      assert.equal(response.status,200)
      times.push(performance.now()-before)
    })
    times.sort((a,b)=>a-b)
    console.log({accounts:n,parallel:32,rps:Math.round(n*1000/(performance.now()-start)),p95ms:Math.round(times[9500])})
    if (process.env.PACED === '1') {
      // Scenario only. A 2.2s provider hold approximates the earlier synthetic median.
      // Issue on a schedule so a slow request cannot conceal load by pacing the next one.
      delay = 2200
      const delivery = performance.now()
      const paced = await Promise.all(Array.from({length:500}, async (_,i)=>{
        await pause(Math.max(0,delivery+i*40-performance.now()))
        const start = performance.now()
        const response = await request(tokens[i])
        return {ms:performance.now()-start, status:response.status}
      }))
      paced.sort((a,b)=>a.ms-b.ms)
      const failures = paced.filter(item=>item.status!==200).length
      console.log({offeredPerSecond:25,modelDelay:delay,requests:paced.length,failures,peak,
                   p50ms:Math.round(paced[250].ms),p95ms:Math.round(paced[475].ms)})
      assert.equal(failures,0)
      assert.ok(peak<=64)
      const overload = await Promise.all(tokens.slice(500,580).map(request))
      const shed = overload.filter(r=>r.status===503)
      console.log({burst:overload.length,success:overload.filter(r=>r.ok).length,capacity:shed.length})
      assert.equal(shed.length,16)
      assert.equal(overload.filter(r=>r.ok).length,64)
      for (const response of shed) assert.equal((await response.json()).error,'capacity')
      delay = 0
      assert.equal((await request(tokens[580])).status,200)
    }
    // A successful HTTP response can precede a failed database update.
    // Verify every accepted request against its own synthetic login. Rejected
    // calls must not consume either provider capacity or daily budget.
    for (let i=0;;i++) {
      const current = server.drainCounters()
      assert.equal(current.assist_settlement_failed,undefined)
      if (!current.active) break
      assert.ok(i<200,'requests still active after load test')
      await pause(10)
    }
    const {rows} = await pool.query(`SELECT u.request,s.digest FROM usage u
      JOIN sessions s ON s.account=u.account
      WHERE u.request=ANY($1::uuid[]) AND u.kind='reply' AND u.billable AND NOT u.pending`,
      [[...delivered.keys()]])
    const settled = new Map(rows.map(row=>[row.request,row.digest]))
    assert.equal(rows.length,delivered.size)
    assert.equal(settled.size,delivered.size)
    for (const [key,token] of delivered) {
      assert.ok(settled.get(key)?.equals(createHash('sha256').update(token).digest()),'incorrect usage owner')
    }
    const spent = (await budget())-priorBudget
    assert.equal(spent,delivered.size)
    assert.equal(calls-priorCalls,delivered.size)
    console.log({delivered:delivered.size,settled:settled.size,spent,modelCalls:calls-priorCalls})
  }
  limits.global = 1
  const capped = await login('cap')
  assert.equal((await call('assist',message,capped.token)).status,503)
})
