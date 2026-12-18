import {development,arms} from './profile-study.mjs'
import {sizes,assertProtocol} from './bubbleprint.mjs'
import {summarize} from './meaning-study.mjs'
import {practiceArms} from './practice-study.mjs'
import {rows,verdict} from './voice-fidelity.mjs'
import {spawnSync} from 'node:child_process'
import {readFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'

const median = values => {
  const sorted=[...values].sort((a,b)=>a-b)
  return (sorted[Math.floor((values.length-1)/2)]+sorted[Math.floor(values.length/2)])/2
}
const words = text=>text.toLowerCase().replaceAll(/[’']/gu,'').match(/[\p{L}\p{N}]+/gu)?.join(' ')

// No preference score can be inferred from a changed answer. Separate exact
// matches, formatting differences and lexical changes in each paired contrast.
export function report(observations, mode='development', format=null) {
  if(mode==='meaning'||mode==='bubbleprint') {
    if(format) throw Error('The reader must see the exact evaluated output')
    if(mode==='bubbleprint') assertProtocol(observations)
    return summarize(observations,mode==='bubbleprint'?sizes:undefined)
  }
  // Older saved-run callers supplied a boolean stress flag.
  if(typeof mode==='boolean') mode=mode?'stress':'development'
  if(!['development','stress','practice'].includes(mode)) throw Error('Unsupported report mode')
  const stress=mode==='stress', practice=mode==='practice'
  const baseline=practice?'neutral':'base'
  const tasks=stress?rows:development, routes=practice?practiceArms:stress?['base','worked','lunaWorked']:arms
  const byKey=new Map(observations.map(r=>[r.key,r]))
  if(byKey.size!==observations.length || byKey.size!==tasks.length*routes.length*2) throw Error('Expected exactly one output and audit per route and draft')
  function get(key) {
    const row=byKey.get(key)
    if (!row || row.finish!=='stop'||typeof row.answer!=='string'||!row.answer.trim()||
        !Number.isFinite(row.ms)||row.ms<0 || !Number.isFinite(row.price)||row.price<0) throw Error('Missing or invalid result '+key)
    return row
  }
  const metrics={}, texts={}
  for (const route of routes) {
    const outputs=tasks.map(row=>get(row.id+'/'+route))
    const checks=tasks.map(row=>get(row.id+'/'+route+'/audit'))
    const grades=checks.map(check=>verdict(JSON.parse(check.answer)))
    const raw=outputs.map(o=>o.answer.trim())
    const formatted=format?.(raw.map((text,i)=>({text,lang:tasks[i].lang})))
    if(format && (!Array.isArray(formatted)||formatted.length!==raw.length||formatted.some(v=>typeof v!=='string'||!v.trim()))) throw Error('Invalid local formatter results')
    texts[route]=raw
    metrics[route]={
      count:raw.length,medianMS:median(outputs.map(o=>o.ms)),
      checkerMedianMS:median(checks.map(o=>o.ms)),
      pairedMedianAddedMS:median(outputs.map((o,i)=>o.ms-get(tasks[i].id+'/'+baseline).ms)),
      generationUSD:outputs.reduce((s,o)=>s+o.price,0),
      checkerUSD:checks.reduce((s,o)=>s+o.price,0),
      // A script mismatch is independently observable. Correct script alone
      // does not establish that the language, speaker or meaning is right.
      nonLatinMixed:tasks.flatMap((r,i)=>r.lang==='mixed' && /(?=\p{L})\P{Script=Latin}/u.test(raw[i])?[r.id]:[]),
      checkerFlags:tasks.map((r,i)=>grades[i]==='pass'?null:r.id).filter(Boolean),
      localChanges:formatted?.filter((s,i)=>s!==raw[i]).length
    }
  }
  const contrasts=practice?[
    ['neutral','casual'],['neutralDemo','casualDemo'],['neutral','neutralDemo'],['casual','casualDemo']
  ]:stress?[['base','worked'],['base','lunaWorked'],['lunaWorked','worked']]:[
    ['base','profile'],['base','strong'],['strong','strongProfile'],
    ['profile','strongProfile'],['strongProfile','worked'],['base','worked'],['profile','lunaWorked'],['lunaWorked','worked']
  ]
  const changes=contrasts.map(([from,to])=>{
    const same=texts[from].filter((s,i)=>s===texts[to][i]).length
    const wording=texts[from].filter((s,i)=>words(s)!==words(texts[to][i])).length
    return {from,to,same,formatOnly:tasks.length-same-wording,wording}
  })
  // A judge that disagrees with itself on identical bytes cannot decide
  // whether that output is safe. Keep both judgments and escalate the case.
  const judgeDisagreements=[]
  for (const {id} of tasks) {
    const seen=new Map()
    for (const arm of routes) {
      const key=id+'/'+arm
      const answer=get(key).answer
      const grade=verdict(JSON.parse(get(key+'/audit').answer))
      const first=seen.get(answer)
      if(first && first.grade!==grade) judgeDisagreements.push({id,first:first.arm,second:arm})
      else if(!first) seen.set(answer,{arm,grade})
    }
  }
  return {metrics,changes,judgeDisagreements}
}

if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href){
  const [mode,file,formatter]=process.argv.slice(2)
  if(!['development','stress','practice','meaning','bubbleprint'].includes(mode)||!file) throw Error('Expected development|stress|practice|meaning|bubbleprint FILE.jsonl [FORMATTER]')
  const records=readFileSync(file,'utf8').trim().split('\n').map(s=>JSON.parse(s))
  const format=formatter && (drafts=>{
    const child=spawnSync(formatter,[],{input:JSON.stringify(drafts),encoding:'utf8'})
    if(child.status!==0) throw Error('Local formatter failed')
    return JSON.parse(child.stdout)
  })
  console.log(JSON.stringify(report(records,mode,format),null,2))
}
