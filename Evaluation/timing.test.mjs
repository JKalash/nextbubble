import test from 'node:test'
import assert from 'node:assert/strict'
import {summarize} from './timing.mjs'

test('Unequal worker traffic merges before calculating p50 and p95',async()=>{
  const data = await summarize([
    '{"timing_reply_ms_500":18,"timing_reply_failed":20,"http_200":18,"capacity_rejected":4}',
    '{"timing_reply_ms_3000":1,"timing_reply_ms_over":1,"timing_guidance_ms_over":19}',
    '{"timing_translation_ms_2000":19,"timing_translation_ms_over":2,"timing_translation_first_ms_500":21}',
    '{"timing_polish_failed":3,"capacity_rejected":1}'
  ])
  assert.equal(data.capacityRejected,5)
  assert.equal(data.reply.failed,20)
  assert.deepEqual(data.reply.completed,{total:20,within2s:18,p50:'<=500 ms',p95:'<=3000 ms'})
  assert.equal(data.guidance.completed.p50,null)
  assert.equal(data.translation.completed.p95,'>30000 ms')
  assert.equal(data.translation.completed.within2s,19)
  assert.equal(data.translation.first.p95,'<=500 ms')
  assert.equal(data.polish.failed,3)
  assert.equal(data.polish.completed.p95,null)
})

test('Empty, malformed and incomplete speed summaries are not measurements',async()=>{
  for (const row of [{},{under_1s:5},{timing_translation_ms_500:1},{timing_polish_first_ms_over:1},
    {timing_reply_ms_500:-1},{timing_reply_ms_500:2.1},{timing_reply_ms_500:1,timing_other_ms_500:2},
    {timing_reply_ms_500:1,text:'fixture text'}]) await assert.rejects(summarize([JSON.stringify(row)]))
})

test('Sponsored costs and verification failures are distinct from signed-in practice and everyday replies',async()=>{
  const counts=await summarize([
    '{"sponsored_reserved":3,"sponsored_limited":1,"timing_sponsored_failed":2,"sponsored_unverified":3}',
    '{"timing_practice_ms_500":2,"timing_sponsored_ms_1500":1,"timing_reply_ms_2000":4,"sponsored_reserved":1}'
  ])
  assert.deepEqual(counts.intro,{reserved:4,unverified:3,limited:1})
  assert.equal(counts.sponsored.failed,2)
  assert.equal(counts.sponsored.completed.total,1)
  assert.equal(counts.practice.completed.total,2)
  assert.equal(counts.reply.completed.total,4)
  assert.equal((await summarize(['{"sponsored_unverified":3}'])).intro.reserved,0)
})
