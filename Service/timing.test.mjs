import test from 'node:test'
import assert from 'node:assert/strict'
import {once} from 'node:events'
import {randomUUID} from 'node:crypto'
import {api} from './http.mjs'

test('Timing separates reply, guidance, polish and translation, excluding quick failures and partial streams', async t=>{
  const secret = 'fixture-content'
  const replies = ['yes','no','maybe'].map(reply=>({style:'',reply,meaning:''}))
  const content = JSON.stringify({read:'invite',next_move:'ask',replies})
  const frame = (part,finish_reason=null)=>'data: '+JSON.stringify({choices:[{delta:{content:part},finish_reason}]})+'\n\n'
  const db = {
    account:async()=>({id:'test-user'}), reserve:async()=>({remaining:{reply:2}}),
    complete:async()=>{},refund:async()=>{}
  }
  let broken = false
  const server = api({db,identity:{},generate:async body=>{
    if (body.stream) return new Response(frame(' ')+frame('yes')+frame('!')+(broken?'':frame('','stop')))
    return broken ? Response.json({}) : Response.json({choices:[{message:{content},finish_reason:'stop'}]})
  }})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>server.shutdown())
  async function send(kind,polish=false) {
    const data = kind==='translation' ? {text:secret,polish} : {history:[{speaker:'them',text:secret}]}
    return fetch('http://127.0.0.1:'+server.address().port+'/v1/assist',{
      method:'POST',signal:AbortSignal.timeout(4000),
      headers:{'content-type':'application/json','idempotency-key':randomUUID(),authorization:'Bearer '+'a'.repeat(43)},
      body:JSON.stringify({kind,primary:'en',language:'en',...data})
    })
  }
  for(const args of [['reply'],['guidance'],['translation'],['translation',true]]) {
    const response = await send(...args)
    assert.equal(response.status,200)
    await response.text()
  }
  broken = true
  const bad = await send('reply')
  assert.equal(bad.status,502)
  await bad.text()
  await assert.rejects(async()=> (await send('translation')).text())
  assert.equal((await send(secret)).status,400)
  await server.shutdown()
  const report = server.drainCounters()
  const sum = name=>Object.entries(report).filter(([key])=>key.startsWith('timing_'+name+'_ms_'))
    .reduce((n,[,value])=>n+value,0)
  for(const key of ['reply','guidance','polish','translation','polish_first','translation_first'])
    assert.equal(sum(key),1,key)
  assert.equal(report.timing_reply_failed,1)
  assert.equal(report.timing_translation_failed,1)
  assert.equal(report.translation_interrupted,1)
  assert.ok(Object.values(report).every(Number.isSafeInteger))
  assert.doesNotMatch(JSON.stringify(report),/fixture-content|test-user|aaaaa/)
  assert.equal(Object.keys(server.drainCounters()).filter(k=>k.startsWith('timing_')).length,0)
})
