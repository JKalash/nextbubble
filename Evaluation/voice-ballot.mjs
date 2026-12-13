import {createHash,randomInt} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {score,local} from './voice-trial.mjs'

// Persist the assignment in the exported file, not in the reviewer's votes.
export function ballot(rows,results,rand=randomInt) {
  if(rows.length!==30 || new Set(rows.map(r=>r.id)).size!==30) throw Error('Expected 30 unique drafts')
  const deck=rows.map(({id,title,text,pairs,group})=>{
    const found=results.filter(r=>r.id===id && r.answer)
    const get=mode=>{
      const hits=found.filter(r=>r.mode===mode)
      if(hits.length!==1||!hits[0].answer.trim()) throw Error('Missing or duplicated result')
      return hits[0].answer
    }
    const a=rand(2), base=get('base'), challenger=get('pairs')
    return {title,text,examples:pairs.map(p=>p[1]),a,options:a?[base,challenger]:[challenger,base],
      other:[get('examples'),get('rewrite'),local({group},challenger)]}
  })
  for(let i=deck.length-1;i>0;i--){
    const j=rand(i+1)
    ;[deck[i],deck[j]]=[deck[j],deck[i]]
  }
  const json=JSON.stringify(deck).replaceAll('<','\\u003c')
  const id=createHash('sha256').update(json).digest('hex').slice(0,20)
  return readFileSync(new URL('voice-ballot.html',import.meta.url),'utf8')
    .replace('/*score*/',()=>score.toString()).replace('/*deck*/',()=>json).replace('BALLOT_ID',id)
}
