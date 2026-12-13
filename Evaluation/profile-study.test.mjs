import {test} from 'node:test'
import assert from 'node:assert/strict'
import {arms,development,request,nearest,cues,audit} from './profile-study.mjs'
import {rows,axes} from './voice-fidelity.mjs'
import {completion} from '../Service/ai.mjs'
import {report} from './profile-study-report.mjs'

test('controls isolate model, profile and five demonstrations on new fictional texts',()=>{
  const texts = new Set(development.map(r=>r.text))
  assert.equal(texts.size,12)
  for(const row of rows) assert.ok(!texts.has(row.text))
  for(const row of [...development,...rows]){
    const [base,profile,strong,strongProfile,worked,lunaWorked]=arms.map(arm=>request(row,arm))
    if(row.lang!=='mixed') {
      const expected=completion({kind:'translation',primary:row.lang==='en'?'es':'en',language:row.lang,text:row.text})
      assert.deepEqual(base.messages,expected.messages)
    }
    assert.deepEqual({...base,model:strong.model},strong)
    assert.deepEqual({...profile,model:strong.model},strongProfile)
    assert.deepEqual([worked.messages[0],worked.messages.at(-1)],strongProfile.messages)
    assert.deepEqual({...lunaWorked,model:worked.model},worked)
    assert.equal(worked.messages.length,12)
    assert.equal(worked.store,false)
    const turns=worked.messages.slice(1,-1)
    assert.equal(new Set(turns.filter(t=>t.role==='user').map(t=>t.content)).size,5)
    for(const t of turns.filter(t=>t.role==='user'))assert.notEqual(JSON.parse(t.content).text,row.text)
    const review=audit({...row,private:'forbidden'},'invented test answer')
    assert.deepEqual(Object.keys(JSON.parse(review.messages[1].content)).sort(),['candidate','source','sourceLanguage','targetLanguage'])
    assert.ok(!JSON.stringify(review).includes('forbidden'))
    assert.ok(!JSON.stringify(review).includes(turns[1].content))
  }
})

test('retrieval excludes the test source and profile descriptions contain no observed words',()=>{
  const pool=[['who is there','someone'],['let me ask','lemme ask'],['Let me try?','pass']]
  assert.deepEqual(nearest('let me try',pool),[pool[1],pool[0]])
  const lines=['might go to Orchard','might run to Orchard','might ask Orchard']
  assert.ok(cues(lines).includes('often leaves the opening first-person subject implicit when unambiguous'))
  assert.ok(!JSON.stringify(cues(lines)).includes('Orchard'))
  assert.deepEqual(cues(['idk tbh','idk tbh']),[])
})

test('reports separate formatting, wording, checker flags and local spelling effects',()=>{
  const ok=Object.fromEntries(axes.map(a=>[a,'pass']))
  const data=arms.flatMap(arm=>development.flatMap(({id})=>{
    const row={key:id+'/'+arm,ms:arm==='base'?100:400,price:0.001,finish:'stop'}
    return [{...row,answer:arm==='profile'?'I’m in!':arm==='strong'?'yes':'im in'},
      {...row,key:row.key+'/audit',answer:JSON.stringify(arm==='worked'?{}:ok)}]
  }))
  const {metrics,changes,judgeDisagreements}=report(data,'development',lines=>lines.map(l=>'im in'))
  assert.equal(judgeDisagreements.length,12)
  assert.equal(metrics.strong.pairedMedianAddedMS,300)
  assert.equal(metrics.worked.checkerFlags.length,12)
  assert.equal(metrics.strong.localChanges,12)
  assert.equal(changes[0].formatOnly,12)
  assert.equal(changes[1].wording,12)
  const scriptMix=data.map(r=>r.key==='mixed-1/base'?{...r,answer:'OK بعدين'}:r)
  assert.deepEqual(report(scriptMix).metrics.base.nonLatinMixed,['mixed-1'])
  assert.deepEqual(report(scriptMix).metrics.base.checkerFlags,[])
  assert.throws(()=>report(data,'unknown'))
  assert.throws(()=>report(data.slice(1)))
  assert.throws(()=>report([...data,data[1]]))
  assert.throws(()=>report(data,'development',()=>[]))
})

import {schedule,estimate,run} from './profile-study-run.mjs'

test('budget refuses unknown prices and the fixed runner makes exactly two independent calls per generation',async()=>{
  assert.equal(estimate('gpt-6-luna',1000,200),0.0002)
  assert.equal(estimate('gpt-6.1-terra',1000,200),0.002)
  assert.throws(()=>estimate('unpriced',1,1))
  assert.throws(()=>estimate('gpt-6-luna',undefined,100))
  assert.throws(()=>schedule('private'))
  for(const mode of ['development','stress','practice']){
    const results=[]
    await run(mode,async body=>{
      const check=!!body.response_format
      const answer=check?JSON.stringify(Object.fromEntries(axes.map(a=>[a,'pass']))):'fictional draft'
      if(check){
        assert.equal(body.model,mode==='stress'?'gpt-6.1-terra':'gpt-6-luna')
        assert.equal(JSON.parse(body.messages[1].content).candidate,'fictional draft')
      }
      return {model:body.model,choices:[{finish_reason:'stop',message:{content:answer}}],usage:{prompt_tokens:120,completion_tokens:10}}
    },row=>results.push(row))
    assert.equal(results.length,mode==='practice'?96:mode==='stress'?180:144)
    assert.equal(new Set(results.map(r=>r.key)).size,results.length)
    assert.deepEqual(report(results,mode).metrics[mode==='practice'?'neutral':'base'].checkerFlags,[])
  }
})

import {practiceRequest,styles} from './practice-study.mjs'
test('practice demonstrations share only fixed cues and editorial examples with the model',()=>{
  const texts = new Set([...development,...rows].map(r=>r.text))
  assert.throws(()=>practiceRequest(development[0],'unknown'))
  assert.throws(()=>request(development[0],'base',['private draft']))
  for(const row of development) {
    for(const style of ['neutral','casual']) {
      const bare=practiceRequest(row,style)
      const demo=practiceRequest({...row,private:'forbidden'},style+'Demo')
      assert.deepEqual(bare,request(row,'base',styles[style]))
      assert.deepEqual(bare.messages,[demo.messages[0],demo.messages.at(-1)])
      assert.equal(demo.messages.length,8)
      assert.equal(demo.store,false)
      assert.doesNotMatch(JSON.stringify(demo),/forbidden|jacket|coat|blue one|leave a note/i)
      for(const message of demo.messages.slice(1,-1).filter(m=>m.role==='user')) {
        const sample=JSON.parse(message.content)
        assert.ok(!texts.has(sample.text))
        assert.deepEqual({...sample,text:row.text},JSON.parse(bare.messages.at(-1).content))
      }
    }
  }
})
