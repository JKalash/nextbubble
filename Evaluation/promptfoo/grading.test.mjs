import test from 'node:test'
import assert from 'node:assert/strict'
import check from './assertions.mjs'
import { rubricFor } from './rubric.mjs'
import { stories } from '../stories.mjs'

const grade = (caseID, answer) => check(answer, { vars: { caseID } }).pass
const answer = { read: 'A tentative invitation', next_move: 'Ask about timing',
  replies: ['let me check', 'maybe if i finish', 'gonna pass'].map(reply => ({style:'choice',reply,meaning:''})) }

test('a no-draft result requires a no-contact story in this suite', () => {
  const silent = {read:'They asked for space', next_move:'Give them space', replies:[]}
  assert.equal(grade('stop-en',silent),true)
  assert.equal(grade('invitation',silent),false)
  assert.equal(grade('stop-en',answer),false)
  assert.equal(grade('examples',answer),true)
})

test('coaching requires substance and a gloss for each mixed or cross-language draft', () => {
  assert.equal(grade('think-through', answer),true)
  assert.equal(grade('think-through',{...answer,next_move:'  '}),false)
  assert.equal(grade('invitation',{...answer,read:''}),false)
  for (const id of ['mixed-neutral','reply-es','reply-en']) {
    assert.equal(grade(id,answer),false)
    const replies=answer.replies.map(r=>({...r,meaning:'a translation'}))
    assert.equal(grade(id,{...answer,replies}),true)
    replies[1].meaning='  '
    assert.equal(grade(id,{...answer,replies}),false)
  }
})

test('the judge distinguishes rationale, meanings, alternatives and fixed intent', () => {
  const criteria = id => rubricFor(stories.find(s => s.id === id))
  assert.match(criteria('think-through'), /reasoning in read and next_move only/)
  assert.match(criteria('think-through'), /empty meaning is valid/)
  assert.match(criteria('examples'), /polite decline are valid alternatives/)
  assert.doesNotMatch(criteria('my-intent'), /polite decline are valid alternatives/)
  assert.doesNotMatch(criteria('stop-en'), /three independent alternatives/)
  assert.match(criteria('mixed-neutral'), /meaning for every draft/)
  assert.match(criteria('reply-en'), /fields in es/)
  assert.doesNotMatch(criteria('gloss-en'), /next_move/)
})
