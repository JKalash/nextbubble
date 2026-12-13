// Merge minute counters across tasks before taking nearest-rank percentiles.
import {createInterface} from 'node:readline'
import {pathToFileURL} from 'node:url'
import {timingBounds} from '../Service/config.mjs'

const operations = ['reply','guidance','translation','polish','practice','sponsored']
const sponsorship = ['sponsored_reserved','sponsored_unverified','sponsored_limited']
const bounds = [...timingBounds,'over']
const metrics = new Set(operations.map(name=>'timing_'+name+'_failed'))
for (const name of [...operations,'translation_first','polish_first']) {
  for (const bound of bounds) metrics.add('timing_'+name+'_ms_'+bound)
}
export async function summarize(lines) {
  const sums = new Map()
  for await (const line of lines) {
    if (!line.trim()) continue
    const row = JSON.parse(line)
    if (!row || typeof row!=='object' || Array.isArray(row)) throw Error('Invalid summary')
    for (const [key,n] of Object.entries(row)) {
      if (!Number.isSafeInteger(n) || n<0) throw Error('Expected nonnegative counts')
      if (key.startsWith('timing_') && !metrics.has(key)) throw Error('Unexpected bucket')
      if (!metrics.has(key) && !sponsorship.includes(key) && key!=='capacity_rejected') continue
      const total = (sums.get(key)??0)+n
      if (!Number.isSafeInteger(total)) throw Error('Counter overflow')
      sums.set(key,total)
    }
  }
  function distribution(name) {
    const bins = bounds.map(bound=>sums.get('timing_'+name+'_ms_'+bound)??0)
    const total = bins.reduce((a,b)=>a+b,0)
    if (!Number.isSafeInteger(total*100)) throw Error('Counter overflow')
    function rank(percent) {
      if (total<20) return null
      let left = Math.ceil(total*percent/100)
      for (const [i,n] of bins.entries()) {
        left -= n
        if (left<=0) return bounds[i]==='over' ? '>30000 ms' : '<='+bounds[i]+' ms'
      }
    }
    const within2s = bins.reduce((n,count,i)=>bounds[i]<=2000 ? n+count : n,0)
    return {total,within2s,p50:rank(50),p95:rank(95)}
  }
  const report = {capacityRejected:sums.get('capacity_rejected')??0}
  for (const key of operations) {
    const done = distribution(key)
    const failed = sums.get('timing_'+key+'_failed')??0
    const first = ['translation','polish'].includes(key) ? distribution(key+'_first') : undefined
    if (first && first.total!==done.total) throw Error('Incomplete stream counts')
    if (done.total || failed) report[key] = {completed:done,failed,first}
  }
  if (sponsorship.some(key=>sums.has(key))) {
    report.intro = Object.fromEntries(sponsorship.map(key=>[key.slice('sponsored_'.length),sums.get(key)??0]))
  }
  if (Object.keys(report).length===1) throw Error('No timed requests')
  return report
}

if (process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  try {
    console.log(JSON.stringify(await summarize(createInterface({input:process.stdin})),null,2))
  } catch {
    // A JSON parse error may include pasted text. Never echo the input.
    console.error('Use numeric service summaries with matching first and final stream counts and at least one timed request.')
    process.exitCode = 1
  }
}
