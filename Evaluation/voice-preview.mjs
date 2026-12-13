// Fixed fictional cases only. Writes prompts for an external runner, never calls a model.
import {completion} from '../Service/ai.mjs'
const cases = [
  ['es', 'Maybe after 9, what about you?', ['q haces hoy','yo salgo tarde rn','a las 9 tmb']],
  ['es', "I can pick it up tomorrow, don't pay yet", ['perfecto mil gracias 😊','siii mañana!!','te aviso yo 😊']],
  ['pt', "I might make it by 8, are you still there?", ['vc vai hj','to no uber','vc quer ir tb']],
  ['en', 'im not sure i can come tonight but ill let u know', ['idk rn','omw to work','ill ask tbh']],
  ['en', 'I can send it Friday, is that too late?', ['Yes, absolutely.','I can check.','Thanks for letting me know.']],
  ['en', 'ma ra7 2e2dar abel l 8 dont wait for me', ['ma3 mum rn','yalla b7kik later','omw now']]
]
// The same aggregates the phone can learn from the three fictional examples.
// In production Polish receives aggregate hints only.
const brief = ['lowercase starts','short phrasing']
const casual = [...brief, 'omit final periods', 'casual abbreviations']
const profiles = [casual, [...brief,'emoji when appropriate'], casual, casual,
  ['sentence case','short phrasing','use final periods'], [...brief,'omit final periods','keep Arabizi spellings when present']]
for (const [i,[language,text,examples]] of cases.entries()) {
  for (const withVoice of [false,true]) {
    const body = completion({kind:'translation',primary:'en',language,text,
      ...(language === 'en' ? {polish:true} : {}), ...(withVoice ?
        (process.argv.includes('--habits') ? {styleHints:profiles[i]} : {examples}) : {})})
    console.log(JSON.stringify({...body,max_completion_tokens:96}))
  }
}
