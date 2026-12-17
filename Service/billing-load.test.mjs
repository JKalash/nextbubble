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

// A slow caller can queue for longer than the HTTP exchange. Keep that
// time in the user-facing result. A fast refusal is never a usable pair.
function pairedOutcomes(rows) {
  const ready=[]
  let partialPairs=0, missingPairs=0, readyWithin2s=0
  for (const {due,finished,pair} of rows) {
    if (pair.every(Boolean)) {
      const elapsed=finished-due
      ready.push(elapsed)
      if (elapsed<=2000) readyWithin2s++
    } else if (pair.some(Boolean)) partialPairs++
    else missingPairs++
  }
  ready.sort((a,b)=>a-b)
  return {served:ready.length,partialPairs,missingPairs,readyWithin2s,
    scheduledToReadyP95ms:ready.length ? Math.round(ready[Math.ceil(ready.length*.95)-1]) : null}
}

test('paired latency includes queue time and excludes incomplete responses',()=>{
  const rows=[
    {due:0,finished:2000,pair:[true,true]},
    {due:10,finished:2020,pair:[true,true]},
    {due:20,finished:50,pair:[true,false]},
    {due:30,finished:45,pair:[false,false]}
  ]
  assert.deepEqual(pairedOutcomes(rows),{
    served:2,partialPairs:1,missingPairs:1,readyWithin2s:1,scheduledToReadyP95ms:2010
  })
  assert.equal(pairedOutcomes(rows.slice(2)).scheduledToReadyP95ms,null)
})

// Deliberate synchronization stress, not a forecast of the normal subscriber mix.
// All accounts have one free use. Every second use requires fresh Plus access.
const competing=process.env.BILLING_COMPETING_BENCH==='1'
const mixed=competing || process.env.BILLING_PAIRED_BENCH==='1'
if (mixed || process.env.BILLING_BENCH==='1') test(competing ? '10,000 paired keyboard copies with competing background refreshes'
  : mixed ? '10,000 paired keyboard copies on two replicas'
  : '10,000 QA subscribers at the verification boundary',{timeout:240000},async t=>{
  const host=process.env.NB_TEST_SOCKET
  assert.match(host,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const n=10000, parallel=32
  // Only the artificial provider reports this rate. No live quota is assumed.
  const elevated=process.env.BILLING_CONFIRMED_BENCH==='1'
  if (mixed) assert.ok(!elevated && process.env.BILLING_BENCH!=='1','run paired and synchronized tests separately')
  if (competing) assert.notEqual(process.env.BILLING_PAIRED_BENCH,'1','choose one paired workload')
  const sent=[], checked=new Set()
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
    if (mixed) checked.add(id)
    const now=Date.now()
    await delay(100)
    return Response.json(list([{object:'subscription',id:'sub-'+id,customer_id:id,product_id:'prodtest1',
      environment:'sandbox',store:'app_store',ownership:'purchased',status:'active',gives_access:true,
      current_period_starts_at:now-600000,current_period_ends_at:now+3600000,ends_at:null,
      entitlements:list([{object:'entitlement',id:config.entitlementID,project_id:config.projectID}])}]),
      {headers:{'RevenueCat-Rate-Limit-Current-Limit':String(rpm)}})
  }
  const generate=async body=>{
    modelCalls++
    if (body.stream) return new Response('data: {"choices":[{"delta":{"content":"Hello"},"finish_reason":"stop"}]}\n\n')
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
      const db=store(pool,master,{salesEnabled:false,revenueCat,free,plus,global:mixed ? n*3 : n*2})
      await db.bind({stage:'global',bundle:'org.example.offline',team:'synthetic'})
      const server=api({db,identity:{},generate,plus,revenueCat})
      servers.push(server)
      server.listen(0,'127.0.0.1')
      await once(server,'listening')
      const url='http://127.0.0.1:'+server.address().port+'/v1/assist'
      clients.push({db,assist:(token,kind='reply')=>{
        const key=randomUUID()
        if (mixed) sent.push(key)
        const fields=kind==='reply' ? {history:[{speaker:'them',text:'free on Friday?'}]} : {text:'Hola'}
        return fetch(url,{method:'POST',
          headers:{authorization:'Bearer '+token,'content-type':'application/json','idempotency-key':key},
          body:JSON.stringify({kind,primary:'en',language:'en',...fields})})
      }})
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
  if (mixed) {
    // A bilingual copy uses both tools across replicas.
    // 1 in 20 has already spent the free reply. Half of those also spent the
    // free translation. No product mix or live quota is implied by this input.
    await pool.query(`UPDATE rc_access SET checked_at=now()-interval '6 minutes',
      attempted_at=now()-interval '6 minutes'`)
    const required=new Set()
    let seeded=0
    await batch(async i=>{
      if (i%20) return
      const {db}=clients[i%2]
      const owner=await db.account(tokens[i])
      for (const kind of (i%40 ? ['reply'] : ['reply','translation'])) {
        const key=randomUUID()
        const info=await db.reserve(tokens[i],key,kind)
        assert.equal(info.paid,false)
        required.add(info.billingCustomerID)
        await db.complete(owner,key)
        seeded++
      }
    })
    assert.equal(required.size,500)
    assert.equal(seeded,750)
    if (competing) {
      // The exact same uncovered accounts now contend with 9,500 active
      // grants due for background refresh. Keep their proof valid throughout.
      const current=await pool.query(`UPDATE rc_access SET checked_at=now()-interval '125 seconds',
        attempted_at=now()-interval '125 seconds' WHERE NOT (customer=ANY($1::uuid[]))`,[[...required]])
      assert.equal(current.rowCount,n-required.size)
    }
    const start=performance.now(), lag=[], coveredTimes=[], recheckTimes=[]
    const outcomes=[]
    let deferred=0
    await batch(async i=>{
      // Start 100 pairs per second. Vary which worker gets the paid reply.
      const due=start+i*10
      await delay(Math.max(0,due-performance.now()))
      const then=performance.now()
      lag.push(then-due)
      const side=Math.floor(i/20)%2
      const pair=await Promise.all(['reply','translation'].map(async(kind,j)=>{
        const res=await clients[side^j].assist(tokens[i],kind)
        if (res.status===503) {
          assert.equal((await res.json()).error,'allowance_unverified')
          return false
        }
        assert.equal(res.status,200)
        if (j) assert.match(await res.text(),/Hello/)
        else assert.match((await res.json()).choices[0].message.content,/let me check/)
        return true
      }))
      const finished=performance.now()
      outcomes.push({due,finished,pair})
      deferred+=pair.filter(success=>!success).length
      const times=i%20 ? coveredTimes : recheckTimes
      times.push(finished-then)
    })
    await Promise.all(servers.map(server=>server.shutdown()))
    const percentile=values=>Math.round(values.sort((a,b)=>a-b)[Math.ceil(values.length*.95)-1])
    const {rows:[result]}=await pool.query(`SELECT count(*)::int AS owners,
        sum(uses)::int AS settled,count(*) FILTER (WHERE replies<>1 OR translations<>1)::int AS incomplete
      FROM (SELECT account,count(*) AS uses,
          count(*) FILTER(WHERE kind='reply') AS replies,
          count(*) FILTER(WHERE kind='translation') AS translations
        FROM usage WHERE billable AND NOT pending AND request=ANY($1::uuid[]) GROUP BY account) pairs`,[sent])
    const {rows:[budget]}=await pool.query(`SELECT sum(requests)::int AS spent FROM daily_budget`)
    const outcomesSummary=pairedOutcomes(outcomes)
    const requiredReads=[...required].filter(id=>checked.has(id)).length
    console.log(JSON.stringify({phase:competing ? 'competing' : 'paired',requiredReads,rpm,parallel,...outcomesSummary,deferred,providerCalls,catalogueCalls,
      modelCalls,seeded,...result,seconds:Math.round((performance.now()-start)/100)/10,
      dispatchP95ms:percentile(lag),coveredP95ms:percentile(coveredTimes),recheckP95ms:percentile(recheckTimes)}))
    assert.equal(sent.length,n*2)
    assert.equal(result.settled,modelCalls)
    assert.equal(budget.spent,modelCalls+seeded)
    assert.equal(outcomes.length,n)
    assert.equal(outcomesSummary.partialPairs,result.incomplete)
    assert.equal(outcomesSummary.missingPairs,n-result.owners)
    assert.equal(outcomesSummary.partialPairs+2*outcomesSummary.missingPairs,deferred)
    assert.equal(outcomesSummary.served,n)
    assert.equal(deferred,0)
    assert.equal(result.owners,n)
    assert.equal(result.incomplete,0)
    assert.equal(modelCalls,n*2)
    assert.equal(requiredReads,required.size)
    assert.equal(providerCalls,checked.size)
    if (competing) {
      assert.ok(providerCalls>required.size)
      assert.ok(providerCalls<=24+Math.floor((performance.now()-start)/150))
    } else assert.deepEqual(checked,required)
    return
  }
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
    const burst=phase==='valid' ? (elevated ? 64 : 12) : (elevated ? 128 : 24)
    const upperBound=burst+Math.floor((performance.now()-start)/(elevated ? 3 : 150))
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
