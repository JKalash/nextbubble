import assert from 'node:assert/strict'
import { test } from 'node:test'
import { once } from 'node:events'
import { randomBytes,randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import {setTimeout as delay} from 'node:timers/promises'
import pg from 'pg'
import { api } from './http.mjs'
import { store } from './store.mjs'
import { serviceConfig } from './config.mjs'
import { providerBudget,revenueCatProvider } from './revenuecat-provider.mjs'
import { sandboxBilling,sandboxConfig } from './revenuecat.mjs'

const socket=process.env.NB_TEST_SOCKET
const env={
  NB_BILLING:'revenuecat-sandbox', NB_STAGE:'global', REVENUECAT_PROJECT_ID:'projtest1',
  REVENUECAT_APP_ID:'apptest1', REVENUECAT_ENTITLEMENT_ID:'entltest1',
  REVENUECAT_SECRET_KEY:'sk_'+randomBytes(24).toString('hex'), REVENUECAT_WEBHOOK_SECRET:randomBytes(32).toString('hex'),
  REVENUECAT_MONTHLY_PRODUCT_ID:'prodtest1', REVENUECAT_MONTHLY_SKU:'test.month',
  REVENUECAT_ANNUAL_PRODUCT_ID:'prodtest2', REVENUECAT_ANNUAL_SKU:'test.year'
}
const config=sandboxConfig(env)

test('Only the dedicated sandbox service can load RevenueCat',()=>{
  assert.equal(serviceConfig(env).productID,undefined)
  assert.equal(config.customerCeiling,480)
  assert.equal(sandboxConfig({...env,REVENUECAT_CUSTOMER_RPM:'24000'}).customerCeiling,24000)
  for(const value of ['0','24001','-1','1e3','']) {
    assert.throws(()=>sandboxConfig({...env,REVENUECAT_CUSTOMER_RPM:value}),/CUSTOMER_RPM/)
  }
  assert.throws(()=>revenueCatProvider(config),/provider budget/)
  for(const flags of [{NB_STAGE:'eu-staging'},{NB_STAGE:undefined},{NB_BILLING:'production'},
    {NB_BILLING:undefined},{APPLE_PRODUCT_ID:'direct'},{APPLE_STORE_ENVIRONMENT:'Sandbox'}]){
    assert.throws(()=>serviceConfig({...env,...flags}),/RevenueCat/)
    assert.throws(()=>sandboxConfig({...env,...flags}),/RevenueCat/)
  }
  for(const flags of [{REVENUECAT_SECRET_KEY:'public'}, {REVENUECAT_WEBHOOK_SECRET:config.apiKey},
    {REVENUECAT_ANNUAL_PRODUCT_ID:'prodtest1'},{REVENUECAT_ANNUAL_SKU:'test.month'}]){
    assert.throws(()=>sandboxConfig({...env,...flags}))
  }
  assert.throws(()=>api({productID:'direct',revenueCat:{}}),/Conflicting/)
})

test('Pro-only access is an explicit QA flag restricted to the global RevenueCat sandbox',()=>{
  assert.equal(serviceConfig(env).proRequired,undefined)
  const qa={...env,NB_QA_PRO_REQUIRED:'1'}
  assert.equal(serviceConfig(qa).proRequired,true)
  for(const flags of [{NB_STAGE:'eu-staging'},{NB_STAGE:undefined},{NB_BILLING:undefined},
    {NB_BILLING:'production'},{APPLE_PRODUCT_ID:'direct'},{NB_QA_PRO_REQUIRED:'0'},
    {NB_QA_PRO_REQUIRED:'true'},{NB_QA_PRO_REQUIRED:''}]) {
    assert.throws(()=>serviceConfig({...qa,...flags}),/NB_QA_PRO_REQUIRED|RevenueCat/)
  }
  assert.throws(()=>serviceConfig({NB_QA_PRO_REQUIRED:'1'}),/NB_QA_PRO_REQUIRED/)
  assert.throws(()=>store({},randomBytes(32),{proRequired:true}),/Pro-only QA/)
})

test('Isolated RevenueCat access through HTTP and PostgreSQL',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool=new pg.Pool({host:socket,database:'postgres',options:'-c search_path=revenuecat_tests,pg_catalog'})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA revenuecat_tests')
  const schema=async name=>pool.query(await readFile(new URL(name,import.meta.url),'utf8'))
  await schema('schema.sql')
  const master=randomBytes(32)
  const free={reply:1,guidance:1,translation:1}, plus={reply:5,guidance:3,translation:10}
  const answers=new Map()
  const lookups=[]
  const verify=async id=>{ lookups.push(id); return answers.get(id)?.() ?? null }
  const revenueCat=sandboxBilling(pool,config,verify)
  const limits={free,plus,global:100,salesEnabled:false,revenueCat}
  const db=store(pool,master,limits)
  const binding={stage:'global',team:'synthetic',bundle:'org.example.offline'}
  await assert.rejects(db.bind(binding))
  await schema('revenuecat.sql')
  await schema('revenuecat.sql')
  await db.bind(binding)
  await assert.rejects(store(pool,master,{...limits,revenueCat:undefined}).bind(binding),/binding mismatch/)
  const different=sandboxBilling(pool,{...config,projectID:'projother'},verify)
  await assert.rejects(store(pool,master,{...limits,revenueCat:different}).bind(binding),/binding mismatch/)
  const login=subject=>db.signIn({subject,refreshToken:'fictional'})
  const identity={revoke:async()=>{}}
  const start=async (billing,overrides={})=>{
    const server=api({db:store(pool,master,{...limits,...overrides,revenueCat:billing}),identity,plus,revenueCat:billing})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    t.after(()=>{server.close();server.closeAllConnections()})
    return async (path,key,body,expected=200)=>{
      const response=await fetch('http://127.0.0.1:'+server.address().port+'/v1/'+path,{
        method:body?'POST':'GET',headers:{authorization:'Bearer '+key,'content-type':'application/json',
          ...(path==='assist' && {'idempotency-key':randomUUID()})},
        body:body ? JSON.stringify(body):undefined,signal:AbortSignal.timeout(6000)
      })
      const json=await response.json()
      assert.equal(response.status,expected,JSON.stringify(json))
      return json
    }
  }
  const first=await start(revenueCat)
  const second=await start(sandboxBilling(pool,config,verify))
  const token=await login('first')
  const profile=await first('account',token)
  const customer=profile.billingCustomerID
  const user=await db.account(token)
  assert.ok(customer && customer!==user.id && customer!==user.incarnation)
  assert.equal(profile.appAccountToken,undefined)
  assert.equal(profile.productID,undefined)
  assert.equal(profile.paid,false)
  assert.equal(profile.billingVerificationPending,undefined)
  assert.equal((await second('account',await login('first'))).billingCustomerID,customer)
  assert.equal(lookups.length,0)
  await t.test('SDK connection uses only the signed-in customer and makes no provider request',async()=>{
    const connected=async()=> (await pool.query('SELECT connected FROM rc_access WHERE customer=$1',[customer])).rows[0].connected
    assert.equal(await connected(),false)
    await first('billing/connect',token,{billingCustomerID:randomUUID()},400)
    assert.equal(await connected(),false)
    await first('billing/connect',token,{monthlySKU:'other',plus},400)
    assert.deepEqual(await first('billing/connect',token,{}),{billingCustomerID:customer,
      knownPurchase:false,monthlySKU:'test.month',annualSKU:'test.year',plus})
    assert.equal(await connected(),true)
    assert.equal(lookups.length,0)
  })
  await t.test('operator accounts get fixed limits and the paid share of the daily budget',async()=>{
    const owner=await login('operator'), guest=await login('guest')
    const id=(await db.status(owner)).billingCustomerID
    const day="(now() AT TIME ZONE 'UTC')::date"
    const special=store(pool,master,{...limits,global:5,freeGlobal:4,proAccounts:new Set([id])})
    const status=await special.status(owner)
    assert.deepEqual(status.cap,{reply:1000,guidance:1000,translation:1000})
    assert.equal(status.paid,false)
    assert.equal(status.budget,undefined)
    assert.deepEqual((await special.status(guest)).cap,free)
    const saved=(await pool.query('SELECT * FROM daily_budget')).rows
    await pool.query('DELETE FROM daily_budget')
    await pool.query(`INSERT INTO daily_budget(day,requests) VALUES (${day},4)`)
    await assert.rejects(special.reserve(guest,randomUUID(),'reply'),/capacity/)
    await special.reserve(owner,randomUUID(),'reply')
    await assert.rejects(special.reserve(owner,randomUUID(),'reply'),/capacity/)
    // The Pro-only gate does not lock an operator account.
    const strict=store(pool,master,{...limits,proRequired:true,proAccounts:new Set([id])})
    assert.equal((await strict.status(owner)).proRequired,undefined)
    await strict.reserve(owner,randomUUID(),'reply')
    await assert.rejects(strict.reserve(guest,randomUUID(),'reply'),/pro_required/)
    await pool.query('DELETE FROM daily_budget')
    await pool.query('DELETE FROM accounts WHERE incarnation=ANY($1)',[(await Promise.all([owner,guest].map(t=>db.account(t)))).map(a=>a.incarnation)])
    for(const row of saved) await pool.query('INSERT INTO daily_budget(day,requests) VALUES ($1,$2)',[row.day,row.requests])
  })
  const grant={plan:'annual',period:'trial',renews:true,expiresAt:new Date(Date.now()+3600000),subscriptionID:'subtrial'}
  const event=(fields={})=>({api_version:'1.0',event:{app_user_id:customer,app_id:config.appID,
    environment:'SANDBOX',type:'RENEWAL',id:randomUUID(),...fields}})
  const hook=(value,expected=200,send=first)=>send('revenuecat-events',config.webhookKey,value,expected)
  const refresh=(expected=200)=>first('billing/refresh',token,{},expected)

  await t.test('server identity and product verification own all access decisions',async()=>{
    await first('subscription',token,{transaction:'ignored'},403)
    await first('billing/refresh',token,{paid:true,billingCustomerID:customer},400)
    await first('revenuecat-events',token,event(),401)
    await hook(event({environment:'PRODUCTION'}),400)
    await hook(event({app_id:'other'}),400)
    await hook(event({app_user_id:randomUUID()}))
    assert.deepEqual(lookups,[])
    await hook(event({paid:true,expires_at:Date.now()+3600000}))
    assert.equal((await db.status(token)).paid,false)
    const key=randomUUID()
    await db.reserve(token,key,'reply')
    await db.complete(user,key)
    await assert.rejects(db.reserve(token,randomUUID(),'reply'),{message:'daily_limit'})
    answers.set(customer,()=>grant)
    const active=await refresh()
    assert.equal(active.paid,true)
    assert.equal(active.remaining.reply,4)
    assert.deepEqual(await second('billing/connect',token,{}),{billingCustomerID:customer,
      knownPurchase:true,monthlySKU:'test.month',annualSKU:'test.year',plus})
    const {rows:[{checked_at}]} = await pool.query('SELECT checked_at FROM rc_access WHERE customer=$1',[customer])
    const verifiedUntil = new Date(checked_at.getTime()+300000).toISOString()
    assert.deepEqual(active.revenueCat,{plan:'annual',period:'trial',renews:true,
      expiresAt:grant.expiresAt.toISOString(),verifiedUntil})
    assert.equal((await second('account',token)).revenueCat.verifiedUntil,verifiedUntil)
    assert.equal(JSON.stringify(active).includes('subtrial'),false)
    answers.set(customer,()=>({...grant,renews:false}))
    await hook(event({type:'CANCELLATION'}))
    assert.equal((await db.status(token)).revenueCat.renews,false)
    assert.equal((await db.status(token)).paid,true)
  })
  await t.test('webhook retries, concurrent duplicate and a later refund beat a slow refresh',async()=>{
    const update=event({type:'EXPIRATION'})
    answers.set(customer,()=>{throw Error('offline')})
    await hook(update,503)
    await refresh(503)
    assert.equal((await db.status(token)).paid,true)
    const pending=Promise.withResolvers(), started=Promise.withResolvers()
    answers.set(customer,()=>{started.resolve();return pending.promise})
    const delayed=hook(update)
    await started.promise
    try {
      await hook(update,503,second)
      answers.delete(customer)
      await hook(event({type:'CANCELLATION'}),200,second)
    } finally { pending.resolve(grant) }
    await delayed
    assert.equal((await second('billing/connect',token,{})).knownPurchase,false)
    const n=lookups.length
    await hook(update,200,second)
    assert.equal(lookups.length,n)
    const after=await db.status(token)
    assert.deepEqual(after.cap,free)
    assert.equal(after.revenueCat,undefined)
    assert.equal(after.billingVerificationPending,undefined)
    assert.equal(after.remaining.reply,0)
    await assert.rejects(db.reserve(token,randomUUID(),'reply'),{message:'daily_limit'})
  })
  await t.test('an outage cannot extend time, successful renewal rechecks without checkout',async()=>{
    answers.set(customer,()=>grant)
    await refresh()
    await pool.query("UPDATE rc_access SET checked_at=now()-interval '6 minutes',attempted_at=now()-interval '6 minutes'")
    answers.set(customer,()=>{throw Error('offline')})
    const unavailable=await first('account',token)
    assert.equal(unavailable.paid,false)
    assert.equal(unavailable.billingVerificationPending,true)
    await assert.rejects(db.reserve(token,randomUUID(),'reply'),{status:503,message:'allowance_unverified'})
    const key=randomUUID()
    await db.reserve(token,key,'translation')
    await db.refund(user,key)
    await pool.query("UPDATE rc_access SET checked_at=now()-interval '40 seconds',attempted_at=now()-interval '30 seconds', expires_at=now()-interval '20 seconds'")
    assert.equal((await db.status(token)).paid,false)
    answers.set(customer,()=>({...grant,period:'grace',renews:null}))
    const n=lookups.length
    const reports=await Promise.all([second('account',token),first('account',token)])
    assert.equal(lookups.length,n+1)
    assert.ok(reports.some(report=>report.revenueCat?.period==='grace'))
    assert.equal((await db.status(token)).revenueCat.period,'grace')
    assert.equal((await db.status(token)).billingVerificationPending,undefined)
  })
  await t.test('Account keeps the original deadline during a stalled check and applies a late refund',async()=>{
    const session=await login('slow-account')
    const {incarnation}=await db.account(session)
    const stall=Promise.withResolvers(), started=Promise.withResolvers()
    let checks=0
    const billing=sandboxBilling(pool,config,async(id,signal,priority)=>{
      if (priority==='interactive') return {...grant,subscriptionID:'slow-account'}
      checks++
      started.resolve(priority)
      return stall.promise
    })
    await billing.refresh(incarnation,true)
    await pool.query(`UPDATE rc_access SET checked_at=now()-interval '3 minutes',
      attempted_at=now()-interval '3 minutes' WHERE profile=$1`,[incarnation])
    const deadline=(await db.status(session)).revenueCat.verifiedUntil.toISOString()
    const server=api({db:store(pool,master,{...limits,revenueCat:billing}),identity,plus,revenueCat:billing})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    try {
      const response=await fetch('http://127.0.0.1:'+server.address().port+'/v1/account',{
        headers:{authorization:'Bearer '+session},signal:AbortSignal.timeout(2000)})
      const report=await response.json()
      assert.equal(report.paid,true)
      assert.equal(report.revenueCat.verifiedUntil,deadline)
      assert.equal(await Promise.race([started.promise,delay(1500,'timeout',{ref:false})]),'background')
      assert.equal((await second('account',session)).revenueCat.verifiedUntil,deadline)
      assert.equal(checks,1)
    } finally {
      stall.resolve(null)
      await server.shutdown()
    }
    assert.equal((await db.status(session)).paid,false)
  })
  await t.test('a valid grant delivers a reply before a stalled recheck and drains the late refund',async()=>{
    const stall=Promise.withResolvers(), checking=Promise.withResolvers()
    const content=JSON.stringify({read:'Invitation',next_move:'Decide',
      replies:['let me check','sounds good','no thanks'].map(reply=>({style:'Option',reply,meaning:''}))})
    let checks=0
    const billing=sandboxBilling(pool,config,async()=>{checks++;checking.resolve();return stall.promise})
    const server=api({db:store(pool,master,{...limits,revenueCat:billing}),identity,plus,revenueCat:billing,
      generate:async()=>Response.json({choices:[{finish_reason:'stop',message:{content}}]})})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    const assist=()=>fetch('http://127.0.0.1:'+server.address().port+'/v1/assist',{
      method:'POST',headers:{authorization:'Bearer '+token,'content-type':'application/json','idempotency-key':randomUUID()},
      body:JSON.stringify({kind:'reply',primary:'en',language:'en',history:[{speaker:'them',text:'free on Friday?'}]}),
      signal:AbortSignal.timeout(4000)})
    try {
      await pool.query("UPDATE rc_access SET checked_at=now()-interval '3 minutes', attempted_at=now()-interval '3 minutes' WHERE customer=$1",[customer])
      const result=await assist()
      assert.equal(result.status,200)
      assert.match(await result.text(),/let me check/)
      // Even the database claim is asynchronous. Delivery and the start
      // of the provider call can arrive in either order. Both must happen
      // while the proof is stalled, and shutdown must still drain it.
      await Promise.race([checking.promise,
        delay(1800,null,{ref:false}).then(()=>assert.fail('provider check did not start'))])
      assert.equal(checks,1)
      let stopped=false
      const closing=server.shutdown().then(()=>{stopped=true})
      await new Promise(resolve=>setImmediate(resolve))
      assert.equal(stopped,false)
      stall.resolve(null)
      await closing
      assert.equal((await db.status(token)).paid,false)
      answers.set(customer,()=>grant)
      await refresh()
    } finally {
      stall.resolve(null)
      await server.shutdown()
    }
  })
  await t.test('stale subscriptions check only for an uncovered use and share that check across workers',async t=>{
    const translation={kind:'translation',language:'en',primary:'en',text:'Hola'}
    const reply={kind:'reply',primary:'en',language:'en',history:[{speaker:'them',text:'Hi'}]}
    async function exercise(t) {
      const session=await login(randomUUID())
      const owner=await db.account(session)
      const id=(await db.status(session)).billingCustomerID
      const proof={...grant,subscriptionID:randomUUID()}
      const stale=()=>pool.query(`UPDATE rc_access SET connected=true,subscription=$2,plan='annual',period='trial',
        expires_at=now()+interval '1 hour',checked_at=now()-interval '6 minutes',attempted_at=now()-interval '6 minutes'
        WHERE customer=$1`,[id,proof.subscriptionID])
      await stale()
      const started=Promise.withResolvers(), answer=Promise.withResolvers()
      let checks=0, calls=0
      const workers=[]
      t.after(async()=>{
        answer.resolve(null)
        await Promise.all(workers.map(server=>server.shutdown()))
      })
      for (let i=0;i<2;i++) {
        const billing=sandboxBilling(pool,config,async key=>{
          assert.equal(key,id)
          checks++
          started.resolve()
          return answer.promise
        })
        const server=api({db:store(pool,master,{...limits,revenueCat:billing}),identity,plus,revenueCat:billing,
          generate:async body=>{
            calls++
            if (body.stream) return new Response('data: {"choices":[{"delta":{"content":"Hello"},"finish_reason":"stop"}]}\n\n')
            const content=JSON.stringify({read:'Greeting',next_move:'Decide',
              replies:['hi','hey','hello'].map(reply=>({style:'Option',reply,meaning:''}))})
            return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
          }})
        server.listen(0,'127.0.0.1')
        await once(server,'listening')
        workers.push(server)
      }
      const spend=async (kind,hold=false)=>{
        const key=randomUUID()
        await db.reserve(session,key,kind)
        if (!hold) await db.complete(owner,key)
        return key
      }
      const send=async (index,body,key=randomUUID(),signal=AbortSignal.timeout(5000))=>{
        const res=await fetch('http://127.0.0.1:'+workers[index].address().port+'/v1/assist',{
          method:'POST',headers:{authorization:'Bearer '+session,'content-type':'application/json','idempotency-key':key},
          body:JSON.stringify(body),signal})
        const text=await res.text()
        if (res.ok) assert.match(text,body.kind==='translation' ? /Hello/ : /Greeting/)
        return res.ok ? res.status : [res.status,JSON.parse(text).error]
      }
      const totals=async()=>{
        await Promise.all(workers.map(server=>server.shutdown()))
        const {rows:[row]}=await pool.query(`SELECT count(*)::int AS uses,count(*) FILTER(WHERE pending)::int AS held
          FROM usage WHERE account=$1 AND billable`,[owner.id])
        return {...row,calls,checks}
      }
      const wait=()=>Promise.race([started.promise,delay(1800,null,{ref:false}).then(()=>assert.fail('expected a check'))])
      const counters=()=>workers.map(worker=>worker.drainCounters()).reduce((sum,c)=>{
        sum.needed+=c.assist_verification_needed??0
        sum.deferred+=c.assist_verification_deferred??0
        return sum
      },{needed:0,deferred:0})
      return {wait,answer,proof,spend,send,totals,session,counters}
    }
    await t.test('a free translation does not wait for billing or block the next paid reply',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      const freeUse=f.send(0,translation)
      const first=await Promise.race([freeUse,f.wait().then(()=>'unnecessary lookup')])
      assert.equal(first,200)
      const paid=f.send(1,reply)
      await f.wait()
      f.answer.resolve(f.proof)
      assert.equal(await paid,200)
      assert.deepEqual(f.counters(),{needed:1,deferred:0})
      assert.deepEqual(await f.totals(),{checks:1,calls:2,uses:3,held:0})
    })
    await t.test('two uncovered tools on separate replicas join one paid check',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      await f.spend('translation')
      const first=f.send(0,translation)
      await f.wait()
      const second=f.send(1,reply)
      await delay(120)
      f.answer.resolve(f.proof)
      assert.deepEqual(await Promise.all([first,second]),[200,200])
      assert.deepEqual(await f.totals(),{checks:1,calls:2,uses:4,held:0})
    })
    await t.test('leaving the first request does not cancel the other tool or charge twice',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      await f.spend('translation')
      const cancel=new AbortController()
      const first=f.send(0,translation,randomUUID(),cancel.signal)
      await f.wait()
      const second=f.send(1,reply)
      await delay(50)
      cancel.abort()
      await assert.rejects(first,{name:'AbortError'})
      await delay(50)
      f.answer.resolve(f.proof)
      assert.equal(await second,200)
      assert.deepEqual(await f.totals(),{checks:1,calls:1,uses:3,held:0})
    })
    await t.test('duplicate requests waiting for one check can only spend once',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      const key=randomUUID()
      const first=f.send(0,reply,key)
      await f.wait()
      const second=f.send(1,reply,key)
      await delay(80)
      f.answer.resolve(f.proof)
      const pair=await Promise.all([first,second])
      assert.ok(pair.includes(200))
      assert.deepEqual(pair.find(value=>value!==200),[409,'duplicate'])
      assert.deepEqual(await f.totals(),{checks:1,calls:1,uses:2,held:0})
    })
    await t.test('a failed check releases waiters and keeps the remaining free tool available',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      const first=f.send(0,reply)
      await f.wait()
      const second=f.send(1,reply)
      await delay(60)
      f.answer.reject(Error('offline'))
      assert.deepEqual(await Promise.all([first,second]),[[503,'allowance_unverified'],[503,'allowance_unverified']])
      assert.equal(await f.send(0,translation),200)
      assert.deepEqual(f.counters(),{needed:2,deferred:2})
      assert.deepEqual(f.counters(),{needed:0,deferred:0})
      assert.deepEqual(await f.totals(),{checks:1,calls:1,uses:2,held:0})
    })
    await t.test('a held free use can coexist with a newly verified paid use',async t=>{
      const f=await exercise(t)
      await f.spend('reply',true)
      f.answer.resolve(f.proof)
      assert.equal(await f.send(0,reply),200)
      assert.deepEqual(await f.totals(),{checks:1,calls:1,uses:2,held:1})
    })
    await t.test('a refund while both tools wait permits neither request',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      await f.spend('translation')
      const first=f.send(0,translation)
      await f.wait()
      const second=f.send(1,reply)
      await delay(120)
      f.answer.resolve(null)
      assert.deepEqual(await Promise.all([first,second]),[[429,'daily_limit'],[429,'daily_limit']])
      assert.deepEqual(await f.totals(),{checks:1,calls:0,uses:2,held:0})
    })
    await t.test('logging out before verification completes prevents delivery and charging',async t=>{
      const f=await exercise(t)
      await f.spend('reply')
      const first=f.send(0,reply)
      await f.wait()
      await db.logout(f.session)
      f.answer.resolve(f.proof)
      assert.deepEqual(await first,[401,'sign_in'])
      assert.deepEqual(await f.totals(),{checks:1,calls:0,uses:1,held:0})
    })
  })
  let priorCustomer
  await t.test('a transfer cannot double grant, erasure invalidates the old identifier',async()=>{
    const other=await login('other')
    const destination=(await db.status(other)).billingCustomerID
    priorCustomer=destination
    answers.set(destination,()=>grant)
    await second('billing/refresh',other,{},503)
    assert.equal((await db.status(other)).paid,false)
    answers.delete(customer)
    await hook(event({type:'TRANSFER',transferred_from:[customer],transferred_to:[destination]}))
    assert.equal((await db.status(token)).paid,false)
    assert.equal((await db.status(other)).paid,true)
    await db.remove(other,async()=>{})
    const recreated=await login('other')
    const n=lookups.length
    await hook(event({app_user_id:destination}))
    assert.equal(lookups.length,n)
    assert.notEqual((await db.status(recreated)).billingCustomerID,destination)
    assert.equal((await db.status(recreated)).paid,false)
    await pool.query("UPDATE rc_events SET expires_at=now()-interval '1 minute'")
    await db.clean()
    assert.equal((await pool.query('SELECT FROM rc_events')).rowCount,0)
  })
  await t.test('deletion stores only a sealed old vendor ID and retries confirmation across workers',async()=>{
    const oldest=async()=> (await pool.query('SELECT * FROM rc_erasures ORDER BY created_at')).rows
    const makeDue=()=>pool.query("UPDATE rc_erasures SET retry_at=now()-interval '1 minute'")
    const call=async fn=>db.retryBillingErasures(fn)
    const previous=await oldest()
    assert.equal(previous.length,1)
    assert.equal(previous[0].sealed.length,64)
    const untouched=await login('no billing')
    await db.remove(untouched,async()=>{})
    assert.equal((await oldest()).length,1)
    const seen=[]
    const pending=Promise.withResolvers(),started=Promise.withResolvers()
    const revoke=async(id,queued)=>{seen.push({id,queued});started.resolve();return pending.promise}
    await makeDue()
    const firstJob=call(revoke)
    await started.promise
    try {
      const otherWorker=store(pool,master,limits)
      assert.deepEqual(await otherWorker.retryBillingErasures(revoke),{confirmed:0,waiting:0,review:0,deferred:0})
    } finally { pending.resolve('queued') }
    assert.equal((await firstJob).waiting,1)
    assert.equal(seen.length,1)
    assert.equal(seen[0].id,priorCustomer)
    const [saved]=await oldest()
    assert.equal(saved.state,'queued')
    assert.ok(!saved.sealed.includes(seen[0].id))
    assert.equal(seen[0].queued,false)
    await makeDue()
    assert.equal((await call(async()=>{throw Error('offline')})).deferred,1)
    await makeDue()
    const restarted=store(pool,master,limits)
    const confirmed=await restarted.retryBillingErasures(async(id,queued)=>{
      assert.equal(id,seen[0].id)
      assert.equal(queued,true)
      return 'missing'
    })
    assert.equal(confirmed.confirmed,1)
    assert.equal((await oldest()).length,0)
  })
  await t.test('offer-only connections are covered, stale Apple events and corrupt jobs cannot trigger erasure',async()=>{
    const old=await login('offers')
    const {billingCustomerID:id}=await first('billing/connect',old,{})
    await db.revoked({subject:'offers',occurredAt:new Date(0)})
    assert.equal((await db.status(old)).billingCustomerID,id)
    await db.revoked({subject:'offers',occurredAt:new Date(Date.now()+5000)})
    const fresh=await login('offers')
    const current=(await db.status(fresh)).billingCustomerID
    assert.notEqual(current,id)
    const {rows:[job]}=await pool.query("UPDATE rc_erasures SET retry_at=now(), job=gen_random_uuid() RETURNING sealed")
    const results=await db.retryBillingErasures(async()=>assert.fail('never send a corrupted job'))
    assert.equal(results.deferred,1)
    assert.equal(job.sealed.length,64)
    await pool.query("UPDATE rc_erasures SET retry_at=now(),created_at=now()-interval '8 days'")
    await db.clean()
    assert.equal((await pool.query('SELECT FROM rc_erasures')).rowCount,0)
    await second('billing/connect',fresh,{})
    await db.remove(fresh,async()=>{})
    await pool.query('UPDATE rc_erasures SET retry_at=now()')
    const flagged=await db.retryBillingErasures(async(customer,queued)=>{
      assert.equal(customer,current)
      assert.equal(queued,false)
      return 'review'
    })
    assert.equal(flagged.review,1)
    await pool.query('UPDATE rc_erasures SET retry_at=now()')
    assert.deepEqual(await db.retryBillingErasures(null),{confirmed:0,waiting:0,review:0,deferred:0})
  })
  await t.test('a failed billing enqueue rolls back account erasure and Apple revocation together',async()=>{
    const token=await login('atomic')
    const {billingCustomerID:id}=await first('billing/connect',token,{})
    await pool.query('ALTER TABLE rc_erasures ADD CONSTRAINT force_failure CHECK(false) NOT VALID')
    try {
      await assert.rejects(db.remove(token,async()=>assert.fail('no revocation before commit')),{code:'23514'})
      assert.equal((await db.status(token)).billingCustomerID,id)
      assert.equal((await pool.query('SELECT FROM pending_revocations')).rowCount,0)
    } finally { await pool.query('ALTER TABLE rc_erasures DROP CONSTRAINT force_failure') }
  })
  await t.test('a v2 subscription updates the app allowance and a verified refund removes it',async()=>{
    const appToken=await login('end-to-end')
    const {billingCustomerID:id}=await db.status(appToken)
    const list=items=>({object:'list',items,next_page:null})
    const now=Date.now()
    const product={object:'product',type:'subscription',id:'prodtest2',store_identifier:'test.year',app_id:config.appID}
    const trial={object:'subscription',id:'sub-test-annual',customer_id:id,product_id:product.id,
      environment:'sandbox',store:'app_store',ownership:'purchased',status:'trialing',
      current_period_starts_at:now-60000,current_period_ends_at:now+60000,ends_at:null,
      auto_renewal_status:'will_renew',gives_access:true,
      entitlements:list([{object:'entitlement',id:config.entitlementID,project_id:config.projectID}])}
    const root='https://api.revenuecat.com/v2/projects/'+config.projectID
    const fetchFake=async(url,options)=>{
      assert.equal(options.headers.authorization,'Bearer '+config.apiKey)
      if (url===root+'/products/'+product.id) return Response.json(product)
      assert.equal(url,root+'/customers/'+id+'/subscriptions?environment=sandbox&limit=100')
      return Response.json(list([trial]))
    }
    const app=await start(sandboxBilling(pool,config,revenueCatProvider(config,fetchFake,providerBudget(pool))))
    const report=await app('billing/refresh',appToken,{})
    assert.equal(report.paid,true)
    assert.deepEqual(report.cap,plus)
    assert.deepEqual(report.revenueCat,{plan:'annual',period:'trial',renews:true,
      expiresAt:new Date(now+60000).toISOString(),verifiedUntil:new Date(now+60000).toISOString()})
    assert.equal(report.billingCustomerID,id)
    assert.ok(!JSON.stringify(report).includes(trial.id))
    trial.gives_access=false
    await hook(event({app_user_id:id,type:'CANCELLATION',cancel_reason:'CUSTOMER_SUPPORT'}),200,app)
    const after=await second('account',appToken)
    assert.equal(after.paid,false)
    assert.equal(after.revenueCat,undefined)
    assert.equal(after.billingVerificationPending,undefined)
    assert.deepEqual(after.cap,free)
  })
  await t.test('a discretionary check cannot consume the cooldown just before the grant ends',async()=>{
    const session=await login('near-expiry')
    const {incarnation}=await db.account(session)
    const priorities=[]
    const billing=sandboxBilling(pool,config,async(id,signal,priority)=>{
      priorities.push(priority)
      return {...grant,subscriptionID:'near-expiry'}
    })
    await billing.refresh(incarnation,true)
    for (const [age,remaining] of [[290,3600],[180,10]]) {
      const before=priorities.length
      await pool.query(`UPDATE rc_access SET checked_at=now()-$2*interval '1 second',
        attempted_at=now()-interval '3 minutes',expires_at=now()+$3*interval '1 second'
        WHERE profile=$1`,[incarnation,age,remaining])
      await billing.refresh(incarnation)
      assert.equal((await db.status(session)).paid,true)
      assert.equal(priorities.length,before)
      // Advance the same deadline across expiry, without aging attempted_at.
      await pool.query(`UPDATE rc_access SET checked_at=checked_at-interval '12 seconds',
        expires_at=expires_at-interval '12 seconds' WHERE profile=$1`,[incarnation])
      assert.equal((await db.status(session)).paid,false)
      await billing.verifyAllowance(incarnation,new AbortController().signal)
      assert.equal((await db.status(session)).paid,true)
    }
    await pool.query(`UPDATE rc_access SET checked_at=now()-interval '3 minutes',
      attempted_at=now()-interval '3 minutes' WHERE profile=$1`,[incarnation])
    await billing.refresh(incarnation)
    assert.deepEqual(priorities,['interactive','required','required','background'])
  })
  await t.test('replicas reserve provider capacity for restores and share Retry-After by domain',async()=>{
    const reset=async()=>pool.query("UPDATE rc_limits SET scheduled_until='-infinity',paused_until='-infinity'")
    await reset()
    const a=providerBudget(pool), b=providerBudget(pool)
    // The next required slot opens in 100ms. Only a fresh reservation
    // after refill may authorize the lookup.
    await pool.query("UPDATE rc_limits SET scheduled_until=now()+interval '3.55 seconds' WHERE domain='customer'")
    await a.reserve('customer','required',AbortSignal.timeout(2000))
    await reset()
    // Both workers debit one shared schedule. Simulate a full background
    // burst before the required and interactive checks arrive.
    await pool.query("UPDATE rc_limits SET scheduled_until=now()+interval '2.5 seconds'")
    await assert.rejects(a.reserve('customer','background'))
    await b.reserve('customer','required')
    await assert.rejects(b.reserve('catalogue','background'))
    await a.reserve('catalogue','required')
    await reset()
    const begin=performance.now()
    const batch=await Promise.allSettled(Array.from({length:96},(_,i)=>
      (i%2 ? a : b).reserve('customer','required')))
    const passed=batch.filter(r=>r.status==='fulfilled').length
    assert.ok(passed>=24 && passed<=24+Math.floor((performance.now()-begin)/150))
    await a.reserve('customer','interactive')
    await b.reserve('catalogue','required')
    let calls=0
    const read=revenueCatProvider(config,async()=>{
      calls++
      return new Response('private response',{status:429,headers:{'retry-after':'90'}})
    },a)
    await assert.rejects(read(customer),/verification unavailable/)
    for (const priority of ['interactive','required','background']) {
      await assert.rejects(b.reserve('customer',priority))
    }
    await b.pause('customer','2')
    const {rows:[row]}=await pool.query(`SELECT paused_until > now()+interval '80 seconds' AS held
      FROM rc_limits WHERE domain='customer'`)
    assert.equal(row.held,true)
    await b.reserve('catalogue','interactive')
    await assert.rejects(read(customer))
    assert.equal(calls,1)
    await reset()
    await a.reserve('customer','interactive')
    await b.pause('catalogue',null)
    await assert.rejects(a.reserve('catalogue','interactive'))
    await reset()
  })

  await t.test('Pro-only QA gates requests before charging and honors trial, grace, expiry and refund',async()=>{
    const qa=await start(revenueCat,{proRequired:true})
    const required=store(pool,master,{...limits,proRequired:true})
    const session=await login('pro-only')
    const owner=await db.account(session)
    const snapshot=await qa('account',session)
    assert.equal(snapshot.proRequired,true)
    assert.equal((await first('account',session)).proRequired,undefined)
    for (const key of ['cap','remaining','held']) assert.deepEqual(snapshot[key],{reply:0,translation:0,guidance:0})
    const body={kind:'translation',primary:'es',language:'en',text:'¿Quedamos mañana?'}
    const blocked=async()=>assert.deepEqual(await qa('assist',session,body,403),{error:'pro_required'})
    await blocked()
    for(const kind of Object.keys(plus)) {
      await assert.rejects(required.reserve(session,randomUUID(),kind),{status:403,message:'pro_required'})
    }
    assert.equal((await pool.query('SELECT 1 FROM usage WHERE account=$1',[owner.id])).rowCount,0)
    const id=snapshot.billingCustomerID
    const refresh=()=>qa('billing/refresh',session,{})
    const active=async period=>{
      answers.set(id,()=>({...grant,period,subscriptionID:'qa-only',renews:period==='grace'?null:true}))
      const report=await refresh()
      assert.equal(report.proRequired,true)
      assert.equal(report.revenueCat.period,period)
      assert.deepEqual(report.cap,plus)
      const key=randomUUID()
      assert.equal((await required.reserve(session,key,'reply')).paid,true)
      await required.complete(owner,key)
    }
    await active('trial')
    await pool.query("UPDATE rc_access SET checked_at=now()-interval '6 minutes',attempted_at=now()-interval '6 minutes' WHERE customer=$1",[id])
    answers.set(id,()=>{throw Error('offline')})
    assert.deepEqual(await qa('assist',session,body,503),{error:'allowance_unverified'})
    await active('grace')
    await pool.query("UPDATE rc_access SET expires_at=now()-interval '30 seconds',checked_at=now()-interval '1 minute',attempted_at=now()-interval '1 minute' WHERE customer=$1",[id])
    answers.delete(id)
    await blocked()
    await active('paid')
    answers.delete(id)
    await hook(event({app_user_id:id,type:'CANCELLATION'}))
    await blocked()
    assert.equal((await pool.query('SELECT 1 FROM usage WHERE account=$1',[owner.id])).rowCount,3)
  })

  await t.test('a delayed trial renewal recovers across sessions without extending access or polling free accounts',async()=>{
    const a=await start(revenueCat,{proRequired:true})
    const b=await start(sandboxBilling(pool,config,verify),{proRequired:true})
    const one=await login('delayed-renewal'),two=await login('delayed-renewal')
    const before=lookups.length
    const id=(await a('account',one)).billingCustomerID
    assert.equal((await b('account',two)).billingCustomerID,id)
    assert.equal(lookups.length,before)
    const proof={...grant,subscriptionID:randomUUID()}
    const expire=async(renews=true,manual=false)=>{
      answers.set(id,()=>({...proof,renews}))
      assert.equal((await a('billing/refresh',one,{})).paid,true)
      await pool.query(`UPDATE rc_access SET expires_at=now()-interval '2 seconds',
        checked_at=now()-interval '1 minute',attempted_at=now()-interval '1 minute' WHERE customer=$1`,[id])
      answers.delete(id)
      const pending=manual ? await b('billing/refresh',two,{}) : await b('account',two)
      assert.equal(pending.paid,false)
      assert.equal(pending.cap.reply,0)
      assert.equal(pending.billingVerificationPending,renews || undefined)
    }
    const age=async()=>pool.query("UPDATE rc_access SET attempted_at=now()-interval '16 seconds' WHERE customer=$1",[id])
    const deadline=async()=>(await pool.query('SELECT renewal_retry_until FROM rc_access WHERE customer=$1',[id])).rows[0].renewal_retry_until
    await expire()
    const until=await deadline(), n=lookups.length
    assert.ok(until instanceof Date)
    assert.equal((await a('account',one)).paid,false)
    assert.equal(lookups.length,n)
    await age()
    assert.equal((await b('account',two)).paid,false)
    assert.deepEqual(await deadline(),until)
    await age()
    const started=Promise.withResolvers(), delayed=Promise.withResolvers()
    answers.set(id,()=>{started.resolve();return delayed.promise})
    const first=a('account',one)
    await Promise.race([started.promise,delay(1500,null,{ref:false}).then(()=>assert.fail('expected a retry'))])
    const other=b('account',two)
    await delay(120)
    delayed.resolve({...proof,period:'paid'})
    for(const result of await Promise.all([first,other])) {
      assert.equal(result.revenueCat.period,'paid')
      assert.equal(result.billingVerificationPending,undefined)
    }
    assert.equal(lookups.length,n+2)
    assert.equal(await deadline(),null)

    // Checking a previous purchase (including a second-device offer)
    // can hit the same propagation gap. Do not reopen checkout on a miss.
    await expire()
    const originalDeadline=await deadline()
    for (const [server,token] of [[a,one],[b,two]]) {
      const manual=await server('billing/refresh',token,{})
      assert.equal(manual.paid,false)
      assert.equal(manual.cap.translation,0)
      assert.equal(manual.billingVerificationPending,true)
      assert.deepEqual(await deadline(),originalDeadline)
      assert.equal((await server('billing/connect',token,{})).knownPurchase,true)
    }
    await age()
    answers.set(id,()=>({...proof,period:'paid'}))
    assert.equal((await b('account',two)).revenueCat.period,'paid')
    assert.equal(await deadline(),null)

    for (const reason of ['timeout','webhook','cancelled','manual-timeout','manual-cancelled']) {
      await expire(!reason.endsWith('cancelled'),reason.startsWith('manual-'))
      if (reason.endsWith('timeout')) {
        await pool.query("UPDATE rc_access SET renewal_retry_until=now()-interval '1 second' WHERE customer=$1",[id])
        const final=await b('billing/refresh',two,{})
        assert.equal(final.billingVerificationPending,undefined)
        assert.equal(final.paid,false)
      }
      if (reason==='webhook') await hook(event({app_user_id:id,type:'EXPIRATION'}))
      await age()
      const calls=lookups.length
      const ended=await b('account',two)
      assert.equal(ended.billingVerificationPending,undefined)
      assert.equal(ended.paid,false)
      assert.equal(lookups.length,calls,reason)
    }
  })
})

test('Production RevenueCat supports Weekly + Annual plans, NB_PRO_REQUIRED, sponsored practice and sandbox review fallback',()=>{
  const prodEnv={
    NB_BILLING:'revenuecat-production', NB_STAGE:'global', APPLE_BUNDLE_ID:'com.jkalash.nextbubble',
    NB_PRO_REQUIRED:'1', NB_SPONSORED_PRACTICE:'1', REVENUECAT_ALLOW_SANDBOX_REVIEW:'1',
    REVENUECAT_PROJECT_ID:'projprod1', REVENUECAT_APP_ID:'appprod1', REVENUECAT_ENTITLEMENT_ID:'entlprod1',
    REVENUECAT_SECRET_KEY:'sk_'+'b'.repeat(30), REVENUECAT_WEBHOOK_SECRET:'w'.repeat(40),
    REVENUECAT_WEEKLY_SKU:'com.jkalash.nextbubble.pro.weekly', REVENUECAT_WEEKLY_PRODUCT_ID:'prodweek1',
    REVENUECAT_ANNUAL_SKU:'com.jkalash.nextbubble.pro.yearly', REVENUECAT_ANNUAL_PRODUCT_ID:'prodyear1'
  }
  const sc=serviceConfig(prodEnv)
  assert.equal(sc.proRequired,true)
  const rc=sandboxConfig(prodEnv)
  assert.equal(rc.mode,'revenuecat-production')
  assert.equal(rc.environment,'production')
  assert.equal(rc.allowSandboxReview,true)
  assert.deepEqual(rc.products,{
    prodweek1:{sku:'com.jkalash.nextbubble.pro.weekly',plan:'weekly'},
    prodyear1:{sku:'com.jkalash.nextbubble.pro.yearly',plan:'annual'}
  })
  assert.throws(()=>sandboxConfig({...prodEnv,REVENUECAT_WEEKLY_SKU:undefined,REVENUECAT_WEEKLY_PRODUCT_ID:undefined,
    REVENUECAT_ANNUAL_SKU:undefined,REVENUECAT_ANNUAL_PRODUCT_ID:undefined}),/at least one RevenueCat product/)
})
