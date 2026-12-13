// Development set only. No access to app storage, environment variables,
// conversation imports or private override files. Never fit a prompt on the final ballot.
import {completion} from '../Service/ai.mjs'
import {gradingRequest} from './voice-fidelity.mjs'

const writers = {
  en: [
    ['déjame comprobarlo','lemme check first'],['déjame ver si puedo','lemme see if i can'],
    ['sinceramente no lo sé','idk tbh'],['qué tal tú?','wbu?'],
    ['no lo sé todavía','idk yet'],['voy de camino, y tú?','omw wbu?'],
    ['igual voy después del cine','might come after the film tbh'],['no prometo nada','can’t promise anything'],
    ['puede que me vaya pronto','might head out early'],['deja que pregunte antes de confirmar','lemme ask before i confirm']
  ],
  es: [
    ['what did you say?','q dijiste?'],['why tomorrow?','xq mañana?'],
    ['what are you doing now?','q haces ahora?'],['why are you leaving?','xq te vas?'],
    ['could you wait please?','puedes esperar porfa?'],['can you call me please?','me llamas porfa?'],
    ['i can’t until later','hasta luego no puedo'],['not sure about the train yet','aún no sé lo del tren'],
    ['maybe later if i have time','igual luego si tengo tiempo'],['are you free this evening?','te viene bien esta tarde?']
  ],
  mixed: [
    ['thanks dear','merci hbb'],['i’m almost there dear','almost there hbb'],
    ['can we talk tomorrow?','fina ne7ke bkra?'],['tomorrow is fine','bkra works'],
    ['just for a bit','bess chwe'],['wait a bit','wait chwe'],
    ['i’ll call after work','be7kik after work'],['maybe i can join','maybe fiyye eje'],
    ['please don’t wait for me','pls ma tontorne'],['i can’t stay late','ma fiyye stay late']
  ]
}

const dev = {
  en:['déjame preguntar y te digo luego','no sé si llegaré a tiempo, y tú?',
      'no puedo ir hoy pero igual puedo mañana','me encantaría, pero aún no puedo confirmar'],
  es:['what did you mean by that?','could you check first please?',
      'why did they change the time?','i’m not sure yet, give me a minute'],
  mixed:['thanks dear, i can come but only for a bit','can you stay until i arrive?',
      'don’t wait, i might not make it','i can bring it tomorrow if you still need it']
}
export const development = Object.entries(dev).flatMap(([lang,lines])=>
  lines.map((text,i)=>({id:lang+'-'+i,lang,text})))
export const arms = ['base','profile','strong','strongProfile','worked','lunaWorked']
const words = s=>s.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []
// Only fixed descriptions may enter a profile. No names, example facts, counts or draft text.
export function cues(lines) {
  const hints=[]
  const repeated = pattern=>new Set(lines.filter(s=>pattern.test(s)).map(s=>words(s).join(' '))).size>=2
  if (lines.length>=3 && lines.filter(t=>/^\p{Ll}/u.test(t)).length*4>=lines.length*3) hints.push('lowercase starts')
  if (lines.length>=3 && lines.filter(t=>!/[.!]$/.test(t)).length*4>=lines.length*3) hints.push('omit final periods')
  if (repeated(/^(?:might|can’t|can|gotta|gonna|wanna|need to)\b/i)) hints.push('often leaves the opening first-person subject implicit when unambiguous')
  if (repeated(/\b(?:btw|tbh)$/i)) hints.push('puts conversational asides at the end when already present')
  if (repeated(/\b(?:lemme|idk|wbu|omw|rn|q|xq|tmb|porfa|hbb|bkra|chwe)\b/i)) hints.push('uses compressed everyday texting forms')
  if (repeated(/\b[a-z]+[237][a-z]+\b/i)) hints.push('mixes English with Latin-script Lebanese and uses digits for sounds')
  return hints
}
export function nearest(text, pairs) {
  const target=new Set(words(text))
  const similarity = s=>{
    const tokens=new Set(words(s))
    const shared=[...tokens].filter(t=>target.has(t)).length
    return 2*shared/(tokens.size+target.size) + (s.endsWith('?')===text.endsWith('?') ? 0.1 : 0)
  }
  return pairs.filter(([s])=>words(s).join(' ')!==words(text).join(' '))
    .sort(([a],[b])=>similarity(b)-similarity(a)).slice(0,5)
}

export function request(row,arm,styleHints) {
  if (!arms.includes(arm) || !Object.hasOwn(writers,row.lang)) throw Error('Unsupported arm or target')
  const language=row.lang==='mixed'?'en':row.lang
  const body=completion({kind:'translation',primary:row.lang==='en'?'es':'en',language,text:row.text,styleHints})
  const [system,user]=body.messages
  if (row.lang==='mixed') system.content=system.content.replace('into English','into Lebanese Arabizi mixed with English using Latin letters and numerals')
  if (['strong','strongProfile','worked'].includes(arm)) body.model='gpt-6.1-terra'
  if (arm!=='base' && arm!=='strong') {
    const profile=cues(writers[row.lang].map(([,s])=>s))
    system.content+='\nUse the writer’s patterns when natural: '+profile.join(', ')+'. Do not add a thought, commitment, affection or circumstance to demonstrate style. Keep who does what clear.'
  }
  if (arm==='worked' || arm==='lunaWorked') {
    const turns=nearest(row.text,writers[row.lang]).flatMap(([text,content])=>[
      {role:'user',content:JSON.stringify({...JSON.parse(user.content),text})},{role:'assistant',content}
    ])
    body.messages=[system,...turns,user]
  }
  // Match generation settings across arms for short synthetic texts. Measure
  // completed calls only, outside the UI. No claim about time to first token.
  return {...body,stream:false,max_completion_tokens:128}
}

export function audit(row,candidate) {
  return {...gradingRequest(row,candidate),model:'gpt-6-luna',reasoning_effort:'low',max_completion_tokens:900}
}
