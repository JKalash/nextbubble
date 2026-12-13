import assert from 'node:assert/strict'
import {randomBytes,randomUUID} from 'node:crypto'
import {once} from 'node:events'
import {readFile} from 'node:fs/promises'
import {test} from 'node:test'
import {setTimeout as delay} from 'node:timers/promises'
import pg from 'pg'
import {api} from './http.mjs'
import {store} from './store.mjs'
import {sandboxBilling} from './revenuecat.mjs'
import {providerBudget,revenueCatProvider} from './revenuecat-provider.mjs'

// Deliberate synchronization stress, not a forecast of the normal subscriber mix.
// All accounts have one free use. Every second use requires fresh Plus access.
if (process.env.BILLING_BENCH==='1') test('10,000 QA subscribers at the verification boundary',{timeout:240000},async t=>{
  const host=process.env.NB_TEST_SOCKET
  assert.match(host,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const n=10000, parallel=32
  // Only the artificial provider reports this rate. No live quota is assumed.
  const elevated=process.env.BILLING_CONFIRMED_BENCH==='1'
  const rpm=elevated ? 24000 : 480
  const master=randomBytes(32)
  const free={reply:1,guidance:1,translation:1}, plus={reply:3,guidance:2,translation:2}
  const config={projectID:'projtest1',appID:'apptest1',entitlementID:'entltest1',
    apiKey:'sk_synthetic',webhookKey:'fictional',
    products:{prodtest1:{plan:'monthly',sku:'qa.month'},prodtest2:{plan:'annual',sku:'qa.year'}}}
  const pools=[],servers=[],clients=[]
  t.after(async()=>{
    await Promise.all(servers.map(server=>server.shutdown()))
    await Promise.all(pools.map(pool=>pool.end()))
  })
  let modelCalls=0, providerCalls=0, catalogueCalls=0
  const list=items=>({object:'list',items,next_page:null})
  const synthetic=async url=>{
    if (url.endsWith('/products/prodtest1')) {
      catalogueCalls++
      await delay(100)
      return Response.json({object:'product',type:'subscription',id:'prodtest1',store_identifier:'qa.month',app_id:config.appID})
    }
    providerCalls++
    const id=new URL(url).pathname.split('/').at(-2)
    const now=Date.now()
    await delay(100)
    return Response.json(list([{object:'subscription',id:'sub-'+id,customer_id:id,product_id:'prodtest1',
      environment:'sandbox',store:'app_store',ownership:'purchased',status:'active',gives_access:true,
      current_period_starts_at:now-600000,current_period_ends_at:now+3600000,ends_at:null,
      entitlements:list([{object:'entitlement',id:config.entitlementID,project_id:config.projectID}])}]),
      {headers:{'RevenueCat-Rate-Limit-Current-Limit':String(rpm)}})
  }
  const generate=async()=>{
    modelCalls++
    const content=JSON.stringify({read:'Invitation',next_move:'Decide',
      replies:['let me check','sounds good','no thanks'].map(reply=>({style:'Option',reply,meaning:''}))})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  for (let i=0;i<2;i++) {
    const pool=new pg.Pool({host,database:'postgres',max:8,options:'-c search_path=billing_load',statement_timeout:5000})
    pools.push(pool)
    if (!i) {
      await pool.query('CREATE SCHEMA billing_load')
      for (const file of ['schema.sql','revenuecat.sql']) await pool.query(await readFile(new URL(file,import.meta.url),'utf8'))
    }
  }
  async function startWorkers() {
    servers.length=0
    clients.length=0
    // Each burst starts with empty process caches and no confirmed quota.
    for (const pool of pools) {
      const revenueCat=sandboxBilling(pool,config,revenueCatProvider(config,synthetic,providerBudget(pool,rpm)))
      const db=store(pool,master,{salesEnabled:false,revenueCat,free,plus,global:n*2})
      await db.bind({stage:'global',bundle:'org.example.offline',team:'synthetic'})
      const server=api({db,identity:{},generate,plus,revenueCat})
      servers.push(server)
      server.listen(0,'127.0.0.1')
      await once(server,'listening')
      const url='http://127.0.0.1:'+server.address().port+'/v1/assist'
      clients.push({db,assist:token=>fetch(url,{method:'POST',
        headers:{authorization:'Bearer '+token,'content-type':'application/json','idempotency-key':randomUUID()},
        body:JSON.stringify({kind:'reply',primary:'en',language:'en',history:[{speaker:'them',text:'free on Friday?'}]})})})
    }
  }
  async function batch(fn) {
    let cursor=0
    const results=await Promise.allSettled(Array.from({length:parallel},async()=>{
      while (cursor<n) await fn(cursor++)
    }))
    for (const r of results) if (r.status==='rejected') throw r.reason
  }
  await startWorkers()
  const tokens=[]
  await batch(async i=>{tokens[i]=await clients[i%2].db.signIn({subject:'fictional-'+i,refreshToken:'sample'})})
  const pool=pools[0]
  await pool.query(`UPDATE rc_access SET connected=true,subscription='sub-'||customer,plan='monthly',period='paid',
    expires_at=now()+interval '1 hour',checked_at=now()-interval '3 minutes',attempted_at=now()-interval '3 minutes'`)
  for (const phase of ['valid','stale']) {
    if (phase==='stale') {
      await startWorkers()
      // Reset only the synthetic clock fixtures between the two independent bursts.
      await pool.query(`UPDATE rc_access SET checked_at=now()-interval '6 minutes',attempted_at=now()-interval '6 minutes';
        UPDATE rc_limits SET scheduled_until='-infinity'`)
    }
    const before=providerCalls, catalogueBefore=catalogueCalls, start=performance.now(), times=[]
    let served=0, deferred=0
    await batch(async i=>{
      const then=performance.now()
      const response=await clients[1-i%2].assist(tokens[i])
      const body=await response.json()
      if (response.status===200) {
        assert.match(body.choices[0].message.content,/let me check/)
        served++
      } else {
        assert.equal(response.status,503)
        assert.equal(body.error,'allowance_unverified')
        deferred++
      }
      times.push(performance.now()-then)
    })
    // Drain both response settlements and every asynchronous verification
    // before comparing provider counts or advancing the synthetic clock.
    await Promise.all(servers.map(server=>server.shutdown()))
    const lookups=providerCalls-before
    const products=catalogueCalls-catalogueBefore
    assert.ok(products>0 && products<=pools.length)
    const upperBound=(elevated ? 128 : 24)+Math.floor((performance.now()-start)/(elevated ? 3 : 150))
    assert.ok(lookups>0 && lookups<=upperBound)
    assert.equal(served+deferred,n)
    assert.equal(served,phase==='valid' ? n : lookups)
    if (elevated && phase==='stale') assert.equal(deferred,0,'insufficient simulated provider capacity')
    const {rows:[row]}=await pool.query(`SELECT count(*)::int AS settled,count(distinct account)::int AS owners
      FROM usage WHERE billable AND NOT pending`)
    assert.equal(row.owners,n)
    assert.equal(row.settled,modelCalls)
    assert.equal(row.settled,phase==='valid' ? n : n+served)
    times.sort((a,b)=>a-b)
    console.log(JSON.stringify({phase,rpm,parallel,served,deferred,lookups,products,seconds:Math.round((performance.now()-start)/100)/10,p95ms:Math.round(times[9500])}))
  }
})
