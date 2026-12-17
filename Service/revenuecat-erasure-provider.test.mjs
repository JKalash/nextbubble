import {test} from 'node:test'
import assert from 'node:assert/strict'
import {randomUUID} from 'node:crypto'
import {erasureProvider} from './revenuecat-erasure-provider.mjs'

const config={projectID:'projtest1',apiKey:'sk_'+'synthetic'.repeat(4)}
const customer=randomUUID(), other=randomUUID()
const root='https://api.revenuecat.com/v2/projects/projtest1/customers'
const owner={object:'customer',project_id:config.projectID,id:customer}
const list=(items=[],next_page=null)=>({object:'list',items,next_page})
const missing=()=>Response.json({object:'error',type:'resource_missing',retryable:false},{status:404})
const unavailable={message:'RevenueCat erasure unavailable'}

function mock(...pages) {
  const calls=[],slots=[]
  const budget={reserve:async(...args)=>slots.push(args),pause:async(...args)=>slots.push(args)}
  const erase=erasureProvider(config,async(url,options)=>{
    calls.push([options.method,url])
    assert.equal(options.headers.authorization,'Bearer '+config.apiKey)
    assert.equal(options.redirect,'error')
    assert.ok(options.signal instanceof AbortSignal)
    const page=pages.shift()
    if (page instanceof Error) throw page
    assert.ok(page)
    return page instanceof Response ? page : Response.json(page)
  },budget)
  return {erase,calls,slots}
}

test('erasure requires exact ownership, no production history, no other aliases and later verification',async()=>{
  const {erase,calls,slots}=mock(owner,list(),list(),list([{object:'customer.alias',id:customer}]),
    {object:'customer',id:customer,deleted_at:Date.now()},owner,missing(),list())
  assert.equal(await erase(customer,false),'queued')
  assert.equal(await erase(customer,true),'queued')
  assert.equal(await erase(customer,true),'missing')
  const url=root+'/'+customer
  assert.deepEqual(calls,[
    ['GET',url],['GET',url+'/subscriptions?environment=production&limit=1'],
    ['GET',url+'/purchases?environment=production&limit=1'],['GET',url+'/aliases?limit=100'],
    ['DELETE',url],['GET',url],['GET',url],['GET',root+'?search='+customer+'&limit=1']
  ])
  assert.deepEqual(slots,calls.map(()=>['customer','required']))
})

test('cross-project, production, aliased or incomplete customer checks never reach deletion',async()=>{
  for (const pages of [
    [{...owner,id:other}], [{...owner,project_id:'projother'}], [{object:'unknown'}],
    [owner,list([{}])],[owner,list(),list([{}])],[owner,list([],'more')],
    [owner,list(),list(),list([],'https://other.invalid')],
    [owner,list(),list(),list([{object:'customer.alias',id:other}])],
    [owner,list(),list(),list([{id:customer}])],
    [missing(),list([owner])]
  ]) {
    const {erase,calls}=mock(...pages)
    assert.equal(await erase(customer,false),'review')
    assert.ok(calls.every(([method])=>method==='GET'))
  }
  const wrong=mock(owner,list(),list(),list(),{object:'customer',id:other,deleted_at:Date.now()})
  assert.equal(await wrong.erase(customer,false),'review')
})

test('a 404 is inconclusive until the requested project confirms absence',async()=>{
  assert.equal(await mock(missing(),list()).erase(customer,false),'missing')
  for (const pages of [[new Response(null,{status:404})], [Response.json({object:'error'},{status:404})],
    [missing(),missing()], [missing(),{object:'list',items:[]}], [owner,missing()],
    [owner,list(),list(),list(),missing()]]) {
    await assert.rejects(mock(...pages).erase(customer,false),unavailable)
  }
})

test('no redirects, sensitive diagnostics, invalid targets, unbounded payloads or unbudgeted requests',async()=>{
  for (const response of [new Response(null,{status:302}), new Response('x'.repeat(1024*1024+1)),
    new Response(config.apiKey),new Error(customer),new Response(null,{status:403})]) {
    await assert.rejects(mock(response).erase(customer,false),unavailable)
  }
  const {erase,calls,slots}=mock(new Response(null,{status:429,headers:{'retry-after':'90','revenuecat-rate-limit-current-limit':'60'}}))
  await assert.rejects(erase('../other',false),unavailable)
  await assert.rejects(erase(customer,undefined),unavailable)
  await assert.rejects(erase(customer,false,AbortSignal.abort()),unavailable)
  assert.equal(calls.length,0)
  await assert.rejects(erase(customer,false),unavailable)
  assert.deepEqual(slots,[['customer','required'],['customer','90','60']])
  const budget={reserve:()=>{},pause:()=>{}}
  assert.throws(()=>erasureProvider(config,()=>{}))
  assert.throws(()=>erasureProvider({...config,apiKey:'appl_invalid'},()=>{},budget))
  assert.throws(()=>erasureProvider({...config,projectID:'../other'},()=>{},budget))
})
