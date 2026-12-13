import {test} from 'node:test'
import assert from 'node:assert/strict'
import {cases,routes,generate,readMeaning,assessment,summarize} from './meaning-study.mjs'
import {report} from './profile-study-report.mjs'
import {request} from './profile-study.mjs'
import {schedule,run} from './profile-study-run.mjs'

test('all controls use the existing translation fixture and the candidate changes only instructions and model',()=>{
  assert.equal(cases.length,48)
  assert.equal(schedule('meaning').length,144)
  assert.equal(new Set(cases.map(row=>row.text)).size,48)
  for(const row of cases){
    const [base,candidate,strong]=routes.map(arm=>generate(row,arm))
    assert.deepEqual(base,request(row,'base'))
    assert.equal(base.store,false)
    assert.deepEqual(candidate.messages[1],base.messages[1])
    assert.ok(candidate.messages[0].content.startsWith(base.messages[0].content+'\n'))
    assert.deepEqual({...candidate,model:strong.model},strong)
    assert.equal(strong.model,'gpt-6.1-terra')
  }
})

test('the same translated message maps to the same blind input for opposite sources and cannot pass both',()=>{
  for(const row of cases.filter(r=>r.variant==='a')) {
    const sibling=cases.find(r=>r.pair===row.pair&&r.variant==='b')
    const body=readMeaning(row,'fictional translation')
    assert.deepEqual(body,readMeaning(sibling,'fictional translation'))
    const payload=JSON.parse(body.messages[1].content)
    assert.deepEqual(Object.keys(payload).sort(),['first','message','second'])
    assert.ok(payload.first&&payload.second&&payload.first!==payload.second)
    for(const pick of ['first','second']){
      assert.deepEqual([row,sibling].map(item=>assessment(item,payload.message,{pick})).sort(),['match','opposite'])
    }
    for(const pick of ['ambiguous','neither','PASS']) assert.equal(assessment(row,payload.message,{pick}),'unclear')
  }
})

test('an uncertain statement and a firm statement have explicit opposing readings regardless of shuffle',()=>{
  const uncertain=cases.find(r=>r.id==='tomorrow-a')
  for(const message of ['maybe tomorrow','possibly tomorrow','can do tomorrow','could be tomorrow']){
    const {first}=JSON.parse(readMeaning(uncertain,message).messages[1].content)
    const pick=first.includes('might')?'first':'second'
    assert.equal(assessment(uncertain,message,{pick}),'match')
    assert.equal(assessment(uncertain,message,{pick,extra:true}),'unclear')
  }
})

test('incomplete observations fail closed, collapsed pairs and script errors survive an independent verdict',async()=>{
  const results=[]
  await run('meaning', async body=>({
    choices:[{finish_reason:'stop',message:{content:body.response_format?'{"pick":"first"}':'yalla بعدين'}}],
    model:body.model,usage:{prompt_tokens:120,completion_tokens:10}
  }),value=>results.push(value))
  assert.deepEqual(report(results,'meaning'),summarize(results))
  assert.throws(()=>report(results,'meaning',()=>[]))
  const {metrics,readerConflicts}=summarize(results)
  assert.deepEqual(readerConflicts,[])
  const conflict=results.map(r=>r.key==='tomorrow-b/meaning/audit'?{...r,answer:'{"pick":"second"}'}:r)
  assert.equal(summarize(conflict).readerConflicts.length,1)
  for(const data of Object.values(metrics)){
    assert.equal(data.opposite.length,24)
    assert.equal(data.collapsed.length,24)
    assert.equal(data.nonLatin.length,24)
  }
  assert.throws(()=>summarize(results.slice(1)))
  assert.throws(()=>summarize([...results,results[0]]))
})
