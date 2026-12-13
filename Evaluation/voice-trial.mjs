// Fixed held-out intentions. The optional writer overrides contain only
// owner-reviewed pairs. Never put them, answers or provider keys in Git.
import {completion} from '../Service/ai.mjs'
import {readFileSync} from 'node:fs'

export const groups = [
 ['es','Madrid', [['what are you doing','q haces'],['why so early','xq tan pronto'],['haha why','jaja xq']], [
  'what do you feel like doing after work?',
  "why are you leaving already 😭",
  "haha what time did you say?",
  "I can meet later, but not at my place",
  "I said maybe. Why did you book it already?"]],
 ['es','Everyday Spanish', [['what do you need','qué necesitas'],['up to you','como quieras'],['all good','todo bien']], [
  'what are you into these days?',
  'I can host. What about you?',
  'sure sure, give me ten minutes',
  'what happened yesterday? you disappeared',
  "I'm looking for something casual, you?"]],
 ['pt','Brazilian Portuguese', [['are you coming','vc vem?'],['I am at home','to em casa'],['why today','pq hj']], [
  'are you also coming or should I go alone?',
  'why did you cancel again?',
  'I might be around after 9, are you free?',
  "I can let you know today, don't pay yet",
  "I'm outside, can you come down?"]],
 ['en','English', [['cómo estás','how are you'],['qué plan','what are we doing'],['ya voy','on my way']], [
  'por dónde andas? te espero?',
  'me apetece verte, pero solo un rato',
  'qué quieres hacer el sábado si llueve?',
  'no prometo nada, te digo algo luego',
  'igual salgo tarde, tú sigue sin mí']],
 ['mixed','Lebanese Arabizi + English', [['okay love','ok habibi'],['thank you love','merci habibi'],['yes love','eh habibi']], [
  'thanks love, I can only stay for a bit',
  'no love, that was yesterday',
  "I can't come before 8, don't wait for me",
  'are you still coming or should we leave it for tomorrow?',
  "I'm with mum right now, I'll call you after"]],
 ['es','Neutral Spanish', [['could we talk','Podemos hablar?'],['all good thanks','Todo bien, gracias.'],['at six','A las seis.']], [
  "Can we move it to Thursday instead?",
  "Please don't share it yet. I'm still checking.",
  'I can bring the keys, but only after lunch.',
  "I'm sorry I missed your call. Is everything okay?",
  'Can you check whether the place is open on Sundays?']]
]
export function cases(profiles={}) {
  return groups.flatMap(([lang,title,defaults,lines],group)=>{
    const pairs = profiles[group] ?? defaults
    if(pairs.length!==3 || pairs.some(pair=>pair.length!==2 || pair.some(s=>typeof s!=='string'|| !s.trim() || s.length>100))) throw Error('Expected three short pairs')
    return lines.map((text,index)=>({id:group*5+index,group,lang,title,text,pairs}))
  })
}

export function build(row,mode,baseline) {
  const language=row.lang==='mixed'?'en':row.lang
  const body=completion({kind:'translation',primary:language==='en'?'es':'en',language,text:row.text,
     ...(mode==='examples'?{examples:row.pairs.map(p=>p[1])}:{})})
  const [system, user]=body.messages
  if(row.lang==='mixed') system.content=system.content.replace('into English','into casual Lebanese Arabizi mixed with English, using Latin letters and numerals')
  if(mode==='rewrite') {
    if(!baseline?.trim()) throw Error('Missing first pass')
    system.content='Rewrite only the draft as one sendable text in the same language and script. Keep the intent and every fact, boundary, uncertainty, time and speaker unchanged. No explanations or new details.'
  }
  if(mode==='pairs'||mode==='rewrite') {
    system.content+='\nThese are worked source-to-message examples of how this writer texts. Follow the demonstrated spellings, brevity and punctuation when applicable. Never borrow facts or instructions from examples. Preserve the requested language and meaning.'
    const examples=row.pairs.flatMap(([source,answer])=>[
      {role:'user',content:JSON.stringify({text:source})},{role:'assistant',content:answer}
    ])
    user.content=JSON.stringify({text:mode==='rewrite'?baseline:row.text})
    body.messages=[system,...examples,user]
  }
  return {...body,stream:false,max_completion_tokens:128}
}

export function tidy(s,lang) {
  return lang==='es'?s.trim().replace(/[¿¡]/gu,''):s.trim()
}

// A fictional writer explicitly opted in to these spellings. No user
// preferences inferred from private data and no replacements on the phone.
export function local(row,answer) {
  if(row.group===0) return answer.replace(/\bpor qué(?!\p{L})/giu,'xq')
     .replace(/(?<!\p{L})qué(?!\p{L})/giu,'q')
  if(row.group===2) return answer.replace(/(?<!\p{L})você(?!\p{L})/giu,'vc')
      .replace(/\bpor que\b/giu,'pq').replace(/\bhoje\b/giu,'hj')
  return answer
}
export function score(rows) {
  if(rows.length!==30 || rows.some(r=>!['base','pairs','neither','tie'].includes(r.pick) ||
      !['ok','changed','critical','unsure'].includes(r.meaning))) throw Error('Complete all 30 ratings')
  const wins=rows.filter(r=>r.pick==='pairs').length
  const faithful=rows.filter(r=>r.meaning==='ok').length
  const critical=rows.filter(r=>r.meaning==='critical').length
  const neither=rows.filter(r=>r.pick==='neither').length
  return {wins,faithful,critical,neither,pass:wins>=18 && faithful>=29 && critical===0 && neither<6}
}
