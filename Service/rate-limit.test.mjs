import assert from 'node:assert/strict'
import { test } from 'node:test'
import { api, minuteLimit } from './http.mjs'

const slow = {status:429,message:'slow_down'}

test('A full minute table keeps existing counters and bounds overflow without disabling other traffic', () => {
  const account = minuteLimit(2)
  const login = minuteLimit(1)
  const now = 120000
  for (let i=0;i<20000;i++) login('source-'+i,now)
  assert.throws(()=>login('source-0',now),slow)
  login('later',now)
  assert.throws(()=>login('later',now),slow)
  assert.throws(()=>login('source-0',now),slow)
  account('source-0',now)
  account('source-0',now)
  assert.throws(()=>account('source-0',now),slow)
  login('later',now+60000)
  login('source-0',now+60000)
  const returning = minuteLimit(2)
  for (let i=0;i<20001;i++) returning('source-'+i,now)
  returning('source-0',now)
  assert.throws(()=>returning('source-0',now),slow)
})

async function loginTest(t,privateALB) {
  t.mock.timers.enable({apis:['Date'],now:120000})
  let challenges = 0
  const server = api({privateALB,db:{
    admitLogin:async()=>{},
    challenge:async()=>{challenges++;return 'n'.repeat(43)},
    consume:async()=>{},signIn:async()=> 't'.repeat(43),status:async()=>({}),
    account:async()=>({id:'person'})
  },identity:{signIn:async()=>({})}})
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.shutdown())
  const url = 'http://127.0.0.1:'+server.address().port+'/v1/'
  async function send(source,path='challenge') {
    const headers = {'content-type':'application/json'}
    if (source !== undefined) headers['x-forwarded-for'] = source
    const response = await fetch(url+path,{method:path==='account'?'GET':'POST',
      headers:{...headers,authorization:'Bearer '+'t'.repeat(43)},
      body:path==='sign-in'?JSON.stringify({nonce:'n'.repeat(43),code:'sample'}):undefined})
    await response.json()
    return response.status
  }
  return {send,count:()=>challenges}
}

test('Direct listeners ignore forwarded addresses and login saturation leaves accounts available',async t=>{
  const {send,count} = await loginTest(t,false)
  for (let i=0;i<300;i++) assert.equal(await send('192.0.2.'+(i%200+1)),200)
  assert.equal(await send('198.51.100.2','sign-in'),429)
  assert.equal(await send(),429)
  assert.equal(count(),300)
  assert.equal(await send(undefined,'account'),200)
})

test('Only the last appended IPv4 address counts at private ingress, with one budget for challenge and exchange',async t=>{
  const {send,count} = await loginTest(t,true)
  for (const invalid of [undefined,'','192.0.2.1,','192.0.2.1:8080','::1','unknown']) {
    assert.equal(await send(invalid),400)
  }
  assert.equal(count(),0)
  for (let i=0;i<299;i++) assert.equal(await send('192.0.2.'+(i%200+1)+', 198.51.100.1'),200)
  assert.equal(await send('198.51.100.1','sign-in'),200)
  assert.equal(await send('192.0.2.1, 198.51.100.1'),429)
  assert.equal(await send('198.51.100.1, 198.51.100.2'),200)
  assert.equal(count(),300)
})

test('Render proxy mode separates per-client budgets via True-Client-IP / CF-Connecting-IP (IPv4 and IPv6)',async t=>{
  t.mock.timers.enable({apis:['Date'],now:120000})
  let challenges = 0
  const server = api({privateALB:false,trustRenderProxy:true,db:{
    admitLogin:async()=>{},
    challenge:async()=>{challenges++;return 'n'.repeat(43)},
    consume:async()=>{},signIn:async()=> 't'.repeat(43),status:async()=>({}),
    account:async()=>({id:'person'})
  },identity:{signIn:async()=>({})}})
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.shutdown())
  const url = 'http://127.0.0.1:'+server.address().port+'/v1/challenge'
  const hit = async (headers={}) => {
    const r = await fetch(url,{method:'POST',headers:{'content-type':'application/json',...headers}})
    await r.json()
    return r.status
  }
  for (let i=0;i<300;i++) assert.equal(await hit({'true-client-ip':'203.0.113.10'}),200)
  assert.equal(await hit({'true-client-ip':'203.0.113.10'}),429)
  assert.equal(await hit({'true-client-ip':'2001:db8::42'}),200)
  assert.equal(await hit({'cf-connecting-ip':'203.0.113.11'}),200)
  // A caller-supplied True-Client-IP cannot escape an exhausted budget.
  for (let i=1;i<300;i++) assert.equal(await hit({'cf-connecting-ip':'203.0.113.11','true-client-ip':'198.51.100.'+i%250}),200)
  assert.equal(await hit({'cf-connecting-ip':'203.0.113.11','true-client-ip':'198.51.100.251'}),429)
  assert.equal(challenges,601)
})
