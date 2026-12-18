// Fixed fictional writer for a controlled size experiment. These are sample
// analysis results, never a vocabulary for training or profiling in the app.
import {completion} from '../Service/ai.mjs'

export const sizes = ['base','small','full']

const shared = [
  'You tend to open in lowercase, even after a pause.',
  'You drop a final period when it might sound abrupt.',
  'You use compact spoken wording with friends.',
  'You put the practical detail first when making plans.',
  'You keep requests short, with any softener at the end.',
  'You break a second thought off with a comma.',
  'You sometimes omit the opening subject when obvious.',
  'You often tuck uncertainty into the first few words.',
  'You keep a firm boundary brief and direct.',
  'You reserve emoji for reacting to news.'
]
const regional = {
  en:['You write “lemme” for “let me”.','You shorten “I don’t know” to “idk”.'],
  es:['You use “porfa” to soften a favour.','You shorten “qué” to “q” in quick questions.'],
  mixed:['You often use English for logistics inside Lebanese conversation.',
    'You spell “tomorrow” as “bkra” in Lebanese.']
}

export function printRequest({text,lang},size) {
  if(!sizes.includes(size)||!Object.hasOwn(regional,lang)) throw Error('Unknown size or language')
  const patterns = [...shared,...regional[lang]]
  const input={kind:'translation',primary:lang==='en'?'es':'en',language:lang==='mixed'?'en':lang,text}
  if(size!=='base') input.voicePatterns=patterns.slice(0,size==='small'?3:12)
  const body=completion(input)
  // Same synthetic mixed-language target as the existing meaning experiment.
  if(lang==='mixed') {
    const system=body.messages[0]
    if(!system.content.includes('into English')) throw Error('Update the mixed target fixture')
    system.content=system.content.replace('into English','into Lebanese Arabizi mixed with English using Latin letters and numerals')
  }
  return {...body,stream:false,max_completion_tokens:128}
}
