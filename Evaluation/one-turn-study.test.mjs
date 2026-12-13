import test from 'node:test'
import assert from 'node:assert/strict'
import {cases,jobs,build,report,explanation,fingerprint} from './one-turn-study.mjs'
import {completion} from '../Service/ai.mjs'
import {estimate} from './profile-study-run.mjs'

test('only the contextual arm receives one other-speaker line, never the intended sense',()=>{
  assert.equal(cases.length,42)
  assert.equal(jobs.length,147)
  assert.equal(new Set(jobs.map(x=>x.key)).size,jobs.length)
  for(const row of cases) {
    const input={kind:'translation',primary:'en',language:row.lang,text:row.text}
    const current=build(row,'current')
    assert.deepEqual(current,{...completion(input),stream:false,max_completion_tokens:128})
    const empty=build(row,'empty'),prior=build(row,'prior')
    assert.equal(empty.messages[1].content,current.messages[1].content)
    assert.equal(empty.messages[0].content,prior.messages[0].content)
    assert.deepEqual(JSON.parse(prior.messages[1].content),{...input,previous:row.prior})
    assert.equal(prior.messages.length,2)
    if(row.pair){
      const other=cases.find(r=>r.pair===row.pair && r.id!==row.id)
      assert.deepEqual(build(other,'current'),current)
      assert.deepEqual(build(other,'empty'),empty)
      assert.notDeepEqual(build(other,'prior'),prior)
    }
  }
  assert.ok(jobs.every(({body})=>body.model==='gpt-6-luna'&&body.store===false))
})

test('the separate explanation comes from a two-line screenshot and must pass service validation',async()=>{
  const row=cases.find(r=>r.lang==='en'),body=build(row,'read')
  assert.deepEqual(JSON.parse(body.messages[1].content),{kind:'reply',primary:'en',language:'es',screenTurns:2,
    history:[{speaker:'me',text:row.prior},{speaker:'them',text:row.text}]})
  const result=lines=>({choices:[{finish_reason:'stop',message:{content:JSON.stringify({read:'they pass',next_move:'leave it',replies:lines.map(reply=>({style:'ok',reply,meaning:'fine'}))})}}]})
  assert.equal(await explanation(body,result(['a','b','c'])),'they pass')
  assert.equal(await explanation(body,result(['a','a','c'])),'')
  assert.throws(()=>build(cases.find(r=>r.lang==='es'),'read'))
})

test('guard the recording against missing or stale cases, and separate collisions from meaning',()=>{
  const records=jobs.map(({key},i)=>({key,run:fingerprint,input:100,output:12,price:estimate('gpt-6-luna',100,12),
    ms:100+i%3,finish:'stop',answer:key.endsWith('/prior')?key:'Same!'}))
  const stats=report(records)
  assert.equal(stats.current.identical.length,16)
  assert.equal(stats.prior.identical.length,0)
  assert.throws(()=>report(records.slice(0,-1)))
  assert.throws(()=>report([...records,records[0]]))
  const bad=structuredClone(records)
  bad[1].run='another'
  assert.throws(()=>report(bad))
  records.at(-1).answer=''
  assert.throws(()=>report(records))
  records.at(-1).rejected=true
  assert.deepEqual(report(records).read.rejected,[records.at(-1).key])
})

test('standalone keyboard screens have no history boundary and no examples on a fresh profile',()=>{
  const row=cases.find(r=>r.lang==='en')
  assert.deepEqual(JSON.parse(build(row,'keyboard').messages[1].content),{
    kind:'reply',primary:'en',language:'es',examples:[],personal:[],
    history:[{speaker:'me',text:row.prior},{speaker:'them',text:row.text}]
  })
})
