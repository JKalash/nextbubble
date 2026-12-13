import test from 'node:test'
import assert from 'node:assert/strict'
import { stories } from '../stories.mjs'
import { importRun } from '../review.mjs'
import { rubricFor } from './rubric.mjs'
import { inspectRun, reviewSignals } from './replay.mjs'

const drafts = replies => ({read:'A question', next_move:'Consider your answer',
  replies: replies.map(reply => ({reply,style:'option',meaning:'A gloss'}))})
function fixture() {
  const results = stories.map(story => ({
    provider:{id:'nextbubble-live'}, vars:{caseID:story.id}, success:true,
    testCase:{assert:[{type:'llm-rubric',value:rubricFor(story)}]},
    response:{output:story.input.kind === 'translation' ? 'a translation' :
      JSON.stringify(drafts(story.stop ? [] : ['ok', 'let me check', 'no thanks']))}
  }))
  return {results:{results}}
}

test('replay keeps the original verdict separate from local review and exports blind inputs', async () => {
  const saved = fixture()
  const rows = saved.results.results
  rows.find(r=>r.vars.caseID==='think-through').success=false
  rows.find(r=>r.vars.caseID==='draft-es').response.output='todavía no estoy seguro/a'
  rows.find(r=>r.vars.caseID==='mixed-signals').response.output=JSON.stringify(drafts(['no tonight','a','b']))
  const {summary,blind} = inspectRun(saved)
  assert.equal(summary.originalPasses,21)
  assert.deepEqual(summary.originalFailures,['think-through'])
  assert.deepEqual(summary.contractFailures,[])
  assert.deepEqual(summary.reviewFlags,{'draft-es':['unresolved choice'],'mixed-signals':['check timing']})
  assert.equal((await importRun(blind)).length,stories.length)
  assert.doesNotMatch(JSON.stringify(summary),/seguro|no tonight/)
  assert.doesNotMatch(JSON.stringify(blind),/originalPasses|success|reviewFlags|llm-rubric/)
})

test('incomplete, duplicated, mismatched and smoke results cannot be scored as live', () => {
  for (const change of [
    rows=>rows.pop(), rows=>{rows[0]=rows[1]}, rows=>{rows[0].provider.id='nextbubble-contract-smoke'},
    rows=>{rows[0].testCase.assert[0].value=rubricFor(stories[1])},
    rows=>{rows[0].success='true'}
  ]) {
    const saved=fixture()
    change(saved.results.results)
    assert.throws(()=>inspectRun(saved))
  }
})

test('a provider error is visible as a missing response and cannot leak its error detail', () => {
  const saved=fixture()
  saved.results.results[0].success=false
  saved.results.results[0].response={error:'hidden provider details'}
  const result=inspectRun(saved)
  assert.deepEqual(result.summary.contractFailures,['invitation'])
  assert.equal(result.blind.answers[0].answer,null)
  assert.doesNotMatch(JSON.stringify(result),/hidden provider details/)
})

test('review flags distinguish a copied example from current chat evidence', () => {
  const input={history:[{text:'running late'}],personal:['cool, meet outside beacon park']}
  const reply=drafts(['okay! meet outside Beacon Park'])
  assert.deepEqual(reviewSignals(input,reply),['check example overlap'])
  input.history.push({text:'meet outside beacon park tonight'})
  assert.deepEqual(reviewSignals(input,reply),[])
  assert.deepEqual(reviewSignals(input,drafts(['tonight?'])),[])
  assert.deepEqual(reviewSignals(input,drafts(['I can’t see that in this chat'])),['check assistant voice'])
  assert.deepEqual(reviewSignals({text:'esta noche'},'tonight'),[])
})
