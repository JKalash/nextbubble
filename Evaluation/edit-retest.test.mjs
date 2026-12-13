import {test} from 'node:test'
import assert from 'node:assert/strict'
import {request,rows,reversedAbility} from './edit-retest.mjs'

test('reject reversed speaker on short, mixed or multi-clause ability drafts',()=>{
  assert.equal(reversedAbility('thanks, I can only stay briefly','merci, fik dal chwe'),true)
  assert.equal(reversedAbility('I can only wait a little','fiyye entor chwe'),false)
  assert.equal(reversedAbility('you can call later, I cannot right now','fiyye te7ke ba3den, ma fiyye halla2'),true)
  assert.equal(reversedAbility('can you stop by?','fik temro2?'),false)
})
test('fresh edits experiment keeps author examples isolated from shipped translation',()=>{
  assert.equal(new Set(rows.map(r=>r.text)).size,30)
  for(const row of rows){
    const baseline=request(row,'base'),personal=request(row,'edits')
    assert.equal(baseline.model,personal.model)
    assert.equal(JSON.parse(baseline.messages[1].content).edits,undefined)
    assert.deepEqual(JSON.parse(personal.messages[1].content).edits,row.edits)
    assert.match(personal.messages[0].content,/Keep first, second and third person distinct/)
  }
})
