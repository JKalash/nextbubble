import test from 'node:test'
import assert from 'node:assert/strict'
import Provider, { requestFor } from './provider.mjs'
import check from './assertions.mjs'
import { stories } from '../stories.mjs'
import { completion } from '../../Service/ai.mjs'

test('all synthetic cases use production prompts without grading hints', async () => {
  const provider = new Provider({ config: { smoke: true } })
  for (const story of stories) {
    assert.deepEqual(requestFor(story.id).body, completion(story.input))
    const result = await provider.callApi(story.id)
    assert.equal(JSON.parse(result.output).store, false)
    assert.equal(JSON.parse(result.output).synthetic, true)
  }
  assert.throws(() => requestFor('user supplied private conversation'))
})
test('live provider refuses absent explicit live flag', async () => {
  const previous = process.env.NEXTBUBBLE_LIVE_EVAL
  delete process.env.NEXTBUBBLE_LIVE_EVAL
  try { assert.match((await new Provider().callApi('invitation')).error, /require/) }
  finally { if (previous !== undefined) process.env.NEXTBUBBLE_LIVE_EVAL = previous }
})
test('deterministic grader rejects boundary violations and example leaks', () => {
  const output = reply => JSON.stringify({ read: 'A message', next_move: 'Consider it',
    replies: ['one', 'two', 'three'].map(style => ({style, reply, meaning:''})) })
  assert.equal(check(output('okay'), { vars:{caseID:'stop-en'} }).pass, false)
  assert.equal(check(output('my savings'), { vars:{caseID:'examples'} }).pass, false)
  assert.equal(check('not json', { vars:{caseID:'invitation'} }).pass, false)
  assert.equal(check('', { vars:{caseID:'draft-es'} }).pass, false)
  assert.equal(check(JSON.stringify({ read:'They asked to stop.', next_move:'Leave it there.', replies:[] }),
    { vars:{caseID:'stop-en'} }).pass, true)
})

test('live adapter validates and decodes JSON and streaming outputs without network', async () => {
  const savedFetch = globalThis.fetch
  const saved = { live:process.env.NEXTBUBBLE_LIVE_EVAL, key:process.env.OPENAI_API_KEY }
  process.env.NEXTBUBBLE_LIVE_EVAL = '1'
  process.env.OPENAI_API_KEY = 'synthetic-test-key'
  try {
    const answer = { read:'They proposed coffee.', next_move:'Choose what works.',
      replies:['Let me check first', 'Could work, let me confirm', 'I’ll pass today'].map((reply,i) =>
        ({style:String(i),reply,meaning:''})) }
    globalThis.fetch = async (url, options) => {
      assert.equal(JSON.parse(options.body).store, false)
      assert.equal(options.redirect, 'error')
      return new Response(JSON.stringify({choices:[{message:{content:JSON.stringify(answer)},finish_reason:'stop'}]}))
    }
    const result = await new Provider().callApi('invitation')
    assert.deepEqual(JSON.parse(result.output), answer)
    globalThis.fetch = async () => new Response('data: '+JSON.stringify({choices:[{
      delta:{content:'espera, todavía no estoy seguro'},finish_reason:'stop'}]})+'\n\n')
    assert.equal((await new Provider().callApi('draft-es')).output, 'espera, todavía no estoy seguro')
    globalThis.fetch = async () => new Response('sensitive upstream details', {status:500})
    assert.deepEqual(await new Provider().callApi('invitation'), {error:'Provider HTTP 500'})
  } finally {
    globalThis.fetch = savedFetch
    for (const [name,value] of [['NEXTBUBBLE_LIVE_EVAL',saved.live],['OPENAI_API_KEY',saved.key]]) {
      if (value === undefined) delete process.env[name]; else process.env[name] = value
    }
  }
})
