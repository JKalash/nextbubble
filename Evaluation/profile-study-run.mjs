// Fixed fictional cases only. Live requests require explicit opt-in. No file
// inputs, app history, custom URLs, or user-generated example overrides.
import {openSync, closeSync, writeSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
import {development,arms,request,audit} from './profile-study.mjs'
import {practiceArms,practiceRequest} from './practice-study.mjs'
import {rows} from './voice-fidelity.mjs'
import {cases,routes as meaningRoutes,generate,readMeaning} from './meaning-study.mjs'
import {sizes,printRequest,protocol} from './bubbleprint.mjs'

export function schedule(mode) {
  if(mode==='meaning'||mode==='bubbleprint') {
    const arms=mode==='meaning'?meaningRoutes:sizes
    return cases.flatMap((row,i)=>arms.map((_,j)=>({row,arm:arms[(i+j)%arms.length]})))
  }
  if (!['development','stress','practice'].includes(mode)) throw Error('Choose development, stress, practice, meaning or bubbleprint')
  const tasks=mode==='stress'?rows:development
  const routes=mode==='practice'?practiceArms:mode==='stress'?['base','worked','lunaWorked']:arms
  return tasks.flatMap((row,i)=>routes.map((_,j)=>({row,arm:routes[(i+j)%routes.length]})))
}

// Standard short-context USD per million tokens, 13 December 2026.
// Ignore cache savings. Recheck current prices before authorizing a repeat.
export function estimate(model,input,output) {
  if(![input,output].every(n=>Number.isSafeInteger(n)&&n>=0)) throw Error('Missing token usage')
  if(!['gpt-6.1-terra','gpt-6-luna'].includes(model)) throw Error('Unpriced model')
  return (model==='gpt-6.1-terra'?1:0.1)*(input+5*output)/1e6
}

export async function run(mode,invoke,save) {
  const jobs=schedule(mode)
  const translate=mode==='bubbleprint'?printRequest:generate
  const answers=new Map()
  // Rotate order, two calls in flight. Freeze all drafts before the judge
  // sees any output. Each call is independent, with no history or retries.
  for(const checking of [false,true]) {
    for(let i=0;i<jobs.length;i+=2) {
      const tasks=jobs.slice(i,i+2).map(async({row,arm})=>{
        const key=row.id+'/'+arm
        const body=mode==='meaning'||mode==='bubbleprint' ? (checking ? readMeaning(row,answers.get(key)) : translate(row,arm))
          : checking ? audit(row,answers.get(key))
          : mode==='practice' ? practiceRequest(row,arm)
          : request(row,arm)
        if(checking && mode==='stress') body.model='gpt-6.1-terra'
        const start=performance.now()
        const result=await invoke(body)
        const ms=Math.round(performance.now()-start)
        const first=result.choices?.[0]
        const answer=first?.message?.content
        const price=estimate(body.model,result.usage?.prompt_tokens,result.usage?.completion_tokens)
        if(first?.finish_reason!=='stop'||first.message?.refusal||typeof answer!=='string'||!answer.trim()) throw Error('Incomplete answer for '+key)
        if(checking) JSON.parse(answer)
        else answers.set(key,answer)
        save({...(mode==='bubbleprint'?{protocol}:{}),key:checking?key+'/audit':key,
          ms,price,model:result.model,answer,finish:first.finish_reason,
          input:result.usage.prompt_tokens,output:result.usage.completion_tokens})
      })
      const failed=(await Promise.allSettled(tasks)).find(r=>r.status==='rejected')
      if(failed) throw failed.reason
    }
  }
}

async function main([mode,file,...other]) {
  const jobs=schedule(mode)
  if(!file) return console.log('Dry run. Planned fictional generations:',jobs.length,'and independent checks:',jobs.length)
  if(other.length||process.env.NEXTBUBBLE_LIVE_EVAL!=='1'||!process.env.OPENAI_API_KEY) throw Error('Paid run requires explicit live flag and key')
  const fd=openSync(file,'wx',0o600)
  let reserved=0
  async function invoke(body) {
    const payload=JSON.stringify(body)
    const allowance=estimate(body.model,Buffer.byteLength(payload)+256,body.max_completion_tokens)
    if(reserved+allowance>(mode==='practice'?0.04:['meaning','bubbleprint'].includes(mode)?0.14:0.30)) throw Error('Study estimate reached the per-run limit')
    reserved+=allowance
    const response=await fetch('https://api.openai.com/v1/chat/completions',{
      method:'POST',redirect:'error',signal:AbortSignal.timeout(60000),
      headers:{authorization:'Bearer '+process.env.OPENAI_API_KEY,'content-type':'application/json'},
      body:payload
    })
    if(!response.ok) throw Error('Provider HTTP '+response.status)
    const result=await response.json()
    reserved+=estimate(body.model,result.usage?.prompt_tokens,result.usage?.completion_tokens)-allowance
    return result
  }
  try {
    await run(mode,invoke,row=>writeSync(fd,JSON.stringify(row)+'\n'))
    console.log('Estimated USD excluding cache savings and premiums:',reserved.toFixed(5))
  } finally { closeSync(fd) }
}

if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).catch(err=>{
    console.error(err instanceof SyntaxError?'Invalid JSON response':err.message)
    process.exitCode=1
  })
}
