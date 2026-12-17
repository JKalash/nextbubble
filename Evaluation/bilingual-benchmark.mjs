// Score a saved, blinded human review. CI uses synthetic votes only.
import {readFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
import {prepare,score} from './meaning-review.mjs'

export function benchmark(records, votes) {
  const review = prepare(records,'es',undefined,'luna')
  const {byTarget,paired} = score(review,votes)
  const directions = {}
  let passed = true
  for (const target of ['en','es']) {
    const {base,meaning} = byTarget[target]
    const {regressed,recovered,inconclusive} = paired[target]
    const complete = inconclusive.length === 0
    const ok = complete && meaning.changed.length === 0 && meaning.send >= base.send
    passed &&= ok
    directions[target] = {
      total:meaning.total, baselineReady:base.send, candidateReady:meaning.send,
      needsEdit:meaning.edit, changed:meaning.changed, regressed, recovered, inconclusive, ok
    }
  }
  return {run:review.deck.run, directions, passed}
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [recording,ballot] = process.argv.slice(2)
  if (!recording || !ballot) throw Error('Supply a meaning recording and blinded Spanish-English votes')
  const records = readFileSync(recording,'utf8').trim().split('\n').map(line=>JSON.parse(line))
  const result = benchmark(records,JSON.parse(readFileSync(ballot,'utf8')))
  console.log(JSON.stringify(result,null,2))
  if (!result.passed) process.exitCode = 1
}
