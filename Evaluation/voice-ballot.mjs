import {createHash,randomInt} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {local} from './voice-trial.mjs'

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
  return voicePage(deck)
}

// Explain the intended message without asking the writer to decode Spanish
// or showing them one of the proposed translations as a reference answer.
const intentions=new Map([
 ['por dónde andas? te espero?', 'Ask where they are and whether to wait for them.'],
 ['me apetece verte, pero solo un rato', 'You’d like to see them, but you only have a little time.'],
 ['qué quieres hacer el sábado si llueve?', 'Ask about their Saturday plans if it rains.'],
 ['no prometo nada, te digo algo luego', 'You can’t commit yet. Tell them you’ll get back to them later.'],
 ['igual salgo tarde, tú sigue sin mí', 'You might be leaving late. Tell them to go ahead without you.']
])

// Keep the full original assignment hash and indices for earlier reviewers.
// The owner sees only familiar output languages, never the private examples.
export function voicePage(deck){
  const encode=data=>JSON.stringify(data).replaceAll('<','\\u003c')
  const id=createHash('sha256').update(encode(deck)).digest('hex').slice(0,20)
  const cards=deck.flatMap(({title,text,a,options},index)=>{
    const mixed=title==='Lebanese Arabizi + English'
    if(!mixed && title!=='English')return []
    const intent=mixed?text:intentions.get(text)
    if(!intent)throw Error('Missing English intention')
    return [{index,intent,options,a,mixed}]
  })
  if(cards.length!==10||cards.filter(c=>c.mixed).length!==5)throw Error('Expected five cards per voice exercise')
  return readFileSync(new URL('voice-ballot.html',import.meta.url),'utf8')
    .replace('/*cards*/',()=>encode(cards)).replace('BALLOT_ID',id)
}
