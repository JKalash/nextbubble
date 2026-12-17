import assert from 'node:assert/strict'
import { test } from 'node:test'
import { erasurePacing,providerBudget,revenueCatProvider } from './revenuecat-provider.mjs'

const customer = '7579885b-c06a-48b0-96d2-ceb083bfca41'
const previous = '9718b538-d70b-4183-ac9f-64ab052a92be'
const config = {
  projectID:'projTest', appID:'appTest', entitlementID:'entlPlus', apiKey:'fictional-secret',
  products:{
    prodA:{sku:'org.example.month',plan:'monthly'},
    prodB:{sku:'org.example.year',plan:'annual'}
  }
}
const root = 'https://api.revenuecat.com/v2/projects/projTest'
const list = (items, next_page=null)=>({object:'list',items,next_page})
const month = {object:'product',type:'subscription',id:'prodA',store_identifier:'org.example.month',app_id:'appTest'}
const year = {...month,id:'prodB',store_identifier:'org.example.year'}
const plus = {object:'entitlement',id:'entlPlus',project_id:'projTest'}
const inline = (product)=>list([{...plus,products:list([product])}])
const now = Date.now()
const subscription = {
  object:'subscription',id:'subMonthly',customer_id:customer,original_customer_id:customer,
  environment:'sandbox',store:'app_store',ownership:'purchased',product_id:'prodA',
  status:'active',gives_access:true,pending_payment:false,auto_renewal_status:'will_renew',
  current_period_starts_at:now-60000,current_period_ends_at:now+60000,ends_at:now+60000,
  entitlements:inline(month)
}

function mock(...pages) {
  const calls = []
  const read = revenueCatProvider(config,async (url,options)=>{
    calls.push(url)
    assert.equal(options.headers.authorization,'Bearer '+config.apiKey)
    assert.equal(options.redirect,'error')
    assert.ok(options.signal instanceof AbortSignal)
    const page = pages.shift()
    assert.ok(page)
    return page instanceof Response ? page : Response.json(page)
  })
  return {calls,read}
}
const verify = (fields={})=>mock(list([{...subscription,...fields}])).read(customer)
const unavailable = {message:'RevenueCat verification unavailable'}

test('The customer subscription and exact sandbox product determine the current period',async()=>{
  const base = {plan:'monthly',period:'paid',renews:true,subscriptionID:'subMonthly',expiresAt:new Date(now+60000)}
  assert.deepEqual(await verify(),base)
  assert.deepEqual(await verify({auto_renewal_status:'will_not_renew'}),{...base,renews:false})
  assert.deepEqual(await verify({status:'trialing',ends_at:null}),{...base,period:'trial'})
  assert.deepEqual(await verify({status:'in_grace_period',pending_payment:true,
    auto_renewal_status:'requires_price_increase_consent'}),{...base,period:'grace',renews:null})
  assert.deepEqual(await verify({auto_renewal_status:'has_already_renewed',ends_at:now+120000}),base)
  assert.deepEqual(await verify({original_customer_id:previous}),base)
  assert.equal(await verify({customer_id:previous}),null)
})

test('Unrelated or revoked subscriptions and inactive entitlements grant nothing',async()=>{
  for (const fields of [
    {gives_access:false}, {environment:'production'}, {store:'test_store'}, {store:'promotional'},
    {ownership:'family_shared'}, {ownership:'assigned'}, {product_id:'unrelated',entitlements:null},
    {status:'expired'}, {status:'in_billing_retry'}, {status:'paused',current_period_ends_at:null},
    {status:'unknown'}, {status:'incomplete'}, {current_period_starts_at:now+30000},
    {current_period_ends_at:now-1,ends_at:now-1}, {entitlements:list([])},
    {entitlements:list([{...plus,id:'entlOther'}])}, {entitlements:list([{...plus,project_id:'projOther'}])},
    {entitlements:list([{...plus,state:'inactive'}])}, {entitlements:inline({...month,app_id:'appOther'})},
    {entitlements:inline({...month,type:'one_time'})}, {entitlements:inline({...month,store_identifier:year.store_identifier})},
    {entitlements:inline({...month,state:'inactive'})}, {entitlements:inline(year)}
  ]) assert.equal(await verify(fields),null)
  assert.equal(await mock(list([])).read(customer),null)
})

test('Missing nested products use the catalogue, never assume a SKU or cache customer access',async()=>{
  const approved = list([{...subscription,entitlements:list([plus])}])
  const {calls,read} = mock(approved,month,approved,list([]))
  assert.equal((await read(customer)).plan,'monthly')
  assert.equal((await read(customer)).plan,'monthly')
  assert.equal(await read(customer),null)
  const lookup = root+'/customers/'+customer+'/subscriptions?environment=sandbox&limit=100'
  assert.deepEqual(calls,[lookup,root+'/products/prodA',lookup,lookup])
  assert.equal(await mock(approved,{...month,app_id:'appOther'}).read(customer),null)
  await assert.rejects(mock(approved,year).read(customer),unavailable)
})

test('The best verified period across pages wins and supplied page URLs never receive the key',async()=>{
  const monthly = {...subscription,id:'sub/a?&env=production'}
  const annual = {...subscription,id:'subYear',product_id:'prodB',entitlements:inline(year),
    current_period_ends_at:now+120000,ends_at:now+120000}
  const {read,calls} = mock(list([monthly],'https://example.invalid/'),list([annual]))
  assert.deepEqual(await read(customer),{plan:'annual',period:'paid',renews:true,subscriptionID:'subYear',expiresAt:new Date(now+120000)})
  assert.equal(calls[1],calls[0]+'&starting_after='+encodeURIComponent(monthly.id))
  const loop = mock(...Array.from({length:6},(_,n)=>list([{...monthly,id:'sub'+n}],'next')))
  await assert.rejects(loop.read(customer),unavailable)
  assert.equal(loop.calls.length,5)
  await assert.rejects(mock(list([monthly],'next'),list([monthly])).read(customer),unavailable)
})

test('Invalid, partial, aborted and oversized responses fail closed without leaking provider details',async()=>{
  for (const page of [
    {items:[]}, list([null]), list([],'next'), list([{...subscription,entitlements:list([],'next')}]),
    list([{...subscription,current_period_ends_at:null}]), list([{...subscription,ends_at:'tomorrow'}]),
    list([{...subscription,gives_access:'false'}]), list([{...subscription,id:''}]),
    new Response('private transaction detail'), new Response('x'.repeat(1024*1024+1)),
    ...[302,401,404,429,503].map(status=>new Response('private customer detail',{status}))
  ]) await assert.rejects(mock(page).read(customer),unavailable)
  const {calls,read} = mock(list([subscription]))
  await assert.rejects(read('../other'),unavailable)
  await assert.rejects(read(customer,AbortSignal.abort()),unavailable)
  assert.equal(calls.length,0)
  const outage = revenueCatProvider(config,async()=>{ throw new Error(config.apiKey) })
  await assert.rejects(outage(customer),unavailable)
})

test('pagination, product checks and provider cooldowns use the matching quota',async()=>{
  const events=[]
  const budget={reserve:async(domain,priority)=>events.push([domain,priority]),
    pause:async(domain,seconds)=>events.push([domain,seconds])}
  const responses=[Response.json(list([{...subscription,product_id:'prodB',entitlements:inline(year)}],'next')),
    Response.json(list([{...subscription,id:'other',entitlements:list([plus])}])),
    new Response(null,{status:429,headers:{'Retry-After':'70'}})]
  const read=revenueCatProvider(config,async()=>responses.shift(),budget)
  await assert.rejects(read(customer,undefined,'required'),unavailable)
  assert.deepEqual(events,[['customer','required'],['customer','required'],['catalogue','required'],['catalogue','70']])
})

test('increased capacity requires operator and recent customer endpoint confirmation',async()=>{
  let now=1000
  const calls=[]
  const pool={query:async(sql,values)=>{calls.push(values);return {rowCount:1}}}
  const defaultBudget=providerBudget(pool)
  defaultBudget.observe('customer','24000')
  await defaultBudget.reserve('customer','required')
  assert.deepEqual(calls.pop(),['customer',150,3450])
  const budget=providerBudget(pool,24000,()=>now)
  const reserve=async()=>{
    await budget.reserve('customer','required')
    return calls.pop()[1]
  }
  assert.equal(await reserve(),150)
  budget.observe('catalogue','24000')
  const blocked=reserve()
  await Promise.resolve()
  assert.equal(calls.length,0)
  budget.observe('customer','12000')
  assert.equal(await blocked,6)
  budget.observe('customer','99999')
  assert.equal(await reserve(),3)
  now+=60001
  assert.equal(await reserve(),150)
  budget.observe('customer','24000')
  await budget.pause('customer','5')
  assert.equal(await reserve(),150)
  budget.observe('customer','120')
  assert.equal(await reserve(),600)
  for(const value of [null,'','12.3','12000, 12000','0','-1']) {
    budget.observe('customer',value)
    assert.equal(await reserve(),600)
  }
  const read=revenueCatProvider(config,async()=>Response.json(list([]),{headers:{
    'RevenueCat-Rate-Limit-Current-Limit':'18000'}}),budget)
  await read(customer)
  assert.equal(await reserve(),4)
  await budget.reserve('catalogue','required')
  assert.deepEqual(calls.pop(),['catalogue',1250,3750])
})

test('a missing limit or throttle never speeds up a worker after a lower customer limit',async()=>{
  let now=0
  const slots=[]
  const budget=providerBudget({query:async(sql,values)=>{
    slots.push(values)
    return {rowCount:1}
  }},480,()=>now)
  const spacing=async()=>{
    await budget.reserve('customer','required')
    return slots.pop()[1]
  }
  budget.observe('customer','120')
  assert.equal(await spacing(),600)
  now+=60001
  assert.equal(await spacing(),600)
  budget.observe('customer',null)
  assert.equal(await spacing(),600)
  for(const [limit,expected] of [['60',1200],['480',1200],[null,1200]]) {
    const headers={'Retry-After':'90'}
    if(limit) headers['RevenueCat-Rate-Limit-Current-Limit']=limit
    const read=revenueCatProvider(config,async()=>new Response(null,{status:429,headers}),budget)
    await assert.rejects(read(customer),unavailable)
    assert.deepEqual(slots.pop(),['customer',90])
    now+=90001
    assert.equal(await spacing(),expected)
  }
  budget.observe('customer','240')
  assert.equal(await spacing(),300)
  budget.observe('customer','12000')
  assert.equal(await spacing(),150)
})

test('Cold customers share only product metadata and retain independent cancellation and access',async()=>{
  const ready=Promise.withResolvers(), product=Promise.withResolvers()
  let catalogues=0, subscriptions=0
  const read=revenueCatProvider(config,async url=>{
    if (url===root+'/products/prodA') {
      catalogues++
      ready.resolve()
      return product.promise
    }
    subscriptions++
    const id=url.includes(previous) ? previous : customer
    return Response.json(list([{...subscription,customer_id:id,id:'sub-'+id,entitlements:list([plus])}]))
  })
  const controller=new AbortController()
  const first=read(customer,controller.signal)
  await ready.promise
  const second=read(previous)
  await new Promise(resolve=>setImmediate(resolve))
  controller.abort()
  await assert.rejects(first,unavailable)
  product.resolve(Response.json(month))
  assert.equal((await second).subscriptionID,'sub-'+previous)
  assert.equal((await read(customer)).subscriptionID,'sub-'+customer)
  assert.equal(subscriptions,3)
  assert.equal(catalogues,1)
  const unexpanded=list([{...subscription,entitlements:list([plus])}])
  const retry=mock(unexpanded,new Response(null,{status:503}),unexpanded,month)
  await assert.rejects(retry.read(customer),unavailable)
  assert.equal((await retry.read(customer)).plan,'monthly')
  assert.equal(retry.calls.length,4)
})

test('background refreshes leave room for blocked customers and store events on the same ledger',async()=>{
  let scheduled=0
  const ledger={query:async(_sql,[domain,spacing,headroom])=>{
    assert.equal(domain,'customer')
    assert.equal(spacing,150)
    if (scheduled>headroom) return {rowCount:0}
    scheduled+=spacing
    return {rowCount:1}
  }}
  const workers=[providerBudget(ledger),providerBudget(ledger)]
  for (const [priority,count] of [['background',6],['required',18],['interactive',36]]) {
    for(let i=0;i<count;i++) await workers[i%2].reserve('customer',priority)
    await assert.rejects(workers[0].reserve('customer',priority),/Invalid RevenueCat response/)
  }
})

test('erasure batches fit the shared required burst even at lower operator ceilings',()=>{
  assert.deepEqual(erasurePacing(),{batch:4,gap:0})
  assert.deepEqual(erasurePacing(24000),{batch:4,gap:0})
  assert.deepEqual(erasurePacing(240),{batch:2,gap:0})
  assert.deepEqual(erasurePacing(100),{batch:1,gap:0})
  assert.deepEqual(erasurePacing(80),{batch:1,gap:900})
})

test('one required check can wait for refill, without bypassing a pause or retrying HTTP',async()=>{
  let queries=0, calls=0
  const budget=providerBudget({query:async()=>({rowCount:++queries===3 ? 1 : 0})})
  const read=revenueCatProvider(config,async()=>{calls++;return Response.json(list([]))},budget)
  const first=read(customer,undefined,'required')
  await assert.rejects(read(previous,undefined,'required'))
  assert.equal(queries,2)
  assert.equal(await first,null)
  assert.equal(calls,1)
  await assert.rejects(read(previous,undefined,'required'))
  assert.equal(queries,5)
  assert.equal(calls,1)
  const abort=new AbortController()
  const pending=read(customer,abort.signal,'required')
  await Promise.resolve()
  abort.abort()
  await assert.rejects(pending)
  assert.equal(queries,6)
  await assert.rejects(read(customer,undefined,'background'))
  await assert.rejects(read(customer,undefined,'interactive'))
  assert.equal(queries,8)
  assert.equal(calls,1)
  assert.deepEqual(budget.drainCounters(),{
    rc_denied_required:2,rc_denied_background:1,rc_denied_interactive:1,rc_limit_unknown:1
  })
})

test('capacity reports include only aggregate customer numbers from normal lookups',async()=>{
  const {api}=await import('./http.mjs')
  const budget=providerBudget({query:async()=>({rowCount:1})},1200)
  const server=api({revenueCat:{drainProviderCounters:budget.drainCounters}})
  const empty={active:0,peak_active:0}
  const responses=['2400','480',customer,null].map(value=>Response.json(list([]),
    {headers:value ? {'RevenueCat-Rate-Limit-Current-Limit':value} : {}}))
  responses.push(new Response('private transaction detail',{status:429,headers:{'Retry-After':'60'}}))
  const read=revenueCatProvider(config,async()=>responses.shift(),budget)
  budget.observe('catalogue','48')
  await budget.pause('catalogue','12')
  assert.deepEqual(server.drainCounters(),empty)
  for(let i=0;i<4;i++) assert.equal(await read(customer),null)
  await assert.rejects(read(customer),unavailable)
  assert.equal(responses.length,0)
  assert.deepEqual(server.drainCounters(),{...empty,rc_limit_min_rpm:480,rc_limit_max_rpm:2400,
    rc_limit_samples:2,rc_limit_unknown:2,rc_ceiling_rpm:1200,rc_customer_429:1})
  assert.deepEqual(server.drainCounters(),empty)
  assert.deepEqual(api({}).drainCounters(),empty)
})
