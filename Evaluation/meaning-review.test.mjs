import {test} from 'node:test'
import assert from 'node:assert/strict'
import {prepare,render,score} from './meaning-review.mjs'
import {cases,routes} from './meaning-study.mjs'

const records=cases.flatMap(row=>routes.flatMap(arm=>{
  const key=row.id+'/'+arm
  const metrics={ms:5,price:0,finish:'stop'}
  return [
    {key,answer:'output '+row.pair+(arm==='base'?'':' variant'),...metrics},
    {key:key+'/audit',answer:'{"pick":"first"}',...metrics}
  ]
}))
const first=()=>0
const last=n=>n-1

test('one language pair per page, no model identity, audits or recorded metadata',()=>{
  for (const language of ['es','mixed']) {
    const review=prepare(records,language)
    assert.equal(review.deck.cards.length,24)
    assert.equal(review.lookup.size,48)
    const page=render(review)
    for (const {lang,text} of cases) assert.equal(review.deck.cards.some(c=>c.source===text),(lang==='mixed')===(language==='mixed'))
    assert.doesNotMatch(page,/strongMeaning|readerMisses|\/audit|gpt-6|json_schema|REVIEW_DATA|fetch\(/)
    assert.match(page,/default-src 'none'/)
    assert.match(page,/\.textContent = choice.text/)
    assert.throws(()=>prepare(records.slice(1),language))
    assert.throws(()=>prepare(records.concat(records[0]),language))
  }
  assert.throws(()=>prepare(records,'all'))
})

test('shuffling retains vote identity, collapsing equal results only for the same source',()=>{
  const review=prepare(records,'es',first)
  const another=prepare(records,'es',last)
  assert.equal(another.deck.run,review.deck.run)
  assert.notDeepEqual(another.deck.cards,review.deck.cards)
  const {id}=review.deck.cards.find(c=>c.source==='no puedo ir hoy pero igual puedo mañana')
    .choices.find(c=>c.text==='output tomorrow variant')
  const vote={run:review.deck.run,votes:{[id]:'certainty'}}
  const result=score(another,vote)
  assert.equal(result.recorded,1)
  assert.equal(result.byTarget.en.base.pending,12)
  for(const key of ['meaning','strongMeaning']) {
    assert.equal(result.byTarget.en[key].pending,11)
    assert.deepEqual(result.byTarget.en[key].changed,[{caseID:'tomorrow-a',reason:'certainty'}])
  }
  assert.throws(()=>score(prepare(records,'mixed'),vote))
  for (const votes of [{unknown:'edit'},{[id]:'pass'},null,[]]) assert.throws(()=>score(review,{...vote,votes}))
  assert.throws(()=>score(review,{...vote,comment:'private'}))
  const changed=records.map((r,i)=>i===0?{...r,answer:'different'}:r)
  assert.throws(()=>score(prepare(changed,'mixed'),{run:prepare(records,'mixed').deck.run,votes:{}}))
})

test('preserves script failures, skips, unclear responses and disagreements independently',()=>{
  const inputs=records.map(r=>r.key.endsWith('/audit')?r:{...r,answer:'مرحبا'})
  const review=prepare(inputs,'mixed')
  const votes={}
  for(const [index,id] of [...review.lookup.keys()].entries()) votes[id]=['send','edit','unsure','skip','timing','timing'][index%6]
  const {byTarget:{mixed}}=score(review,{run:review.deck.run,votes})
  for(const arm of routes) {
    const r=mixed[arm]
    assert.equal(r.wrongScript.length,24)
    assert.deepEqual([r.send,r.edit,r.unsure,r.skip,r.pending,r.changed.length],[4,4,4,4,0,8])
    assert.equal(r.readerMisses.length,4)
    assert.equal(r.readerFlagsOnFaithful.length,4)
  }
})

test('output remains text inside a standalone HTML file',()=>{
  const payload='</script><img src=x onerror=alert(1)>$&'
  const review=prepare(records.map((r,i)=>i===0?{...r,answer:payload}:r),'mixed')
  const page=render(review)
  assert.ok(!page.includes(payload))
  assert.equal(page.match(/<\/script>/g)?.length,1)
  assert.ok(JSON.parse(page.match(/const \{deck,changes,ratings\} = (.*)/)[1]).deck.cards.some(c=>c.choices.some(o=>o.text===payload)))
})
