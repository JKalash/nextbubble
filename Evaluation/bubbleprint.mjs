// Fixed fictional writer for a controlled size experiment. These are sample
// analysis results, never a vocabulary for training or profiling in the app.
import {completion} from '../Service/ai.mjs'

export const sizes = ['base','small','full']
export const protocol = 'bubbleprint-10-20-v2'
export function assertProtocol(records) {
  if(records.some(r=>r.protocol!==protocol)) throw Error('Expected the 0/10/20 Bubbleprint study')
}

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
  'You reserve emoji for reacting to news.',
  'You give the exception its own short clause when it matters.',
  'You often use a question mark in place of asking someone to confirm.',
  'You tend to use a short reply even when someone writes a long question.',
  'You use the simplest verb you know in a language you are learning.',
  'You avoid a formal sign-off even when declining.',
  'You use contractions when they make a line more natural.',
  'You let a question end with two question marks if surprised.',
  'You favour a short pause over an elaborate explanation.'
]
const regional = {
  en:['You write “lemme” for “let me”.','You shorten “I don’t know” to “idk”.'],
  es:['You use “porfa” to soften a favour.','You shorten “qué” to “q” in quick questions.'],
  mixed:['You often use English for logistics inside Lebanese conversation.',
    'You spell “tomorrow” as “bkra” in Lebanese.']
}

// Both personalised arms receive identical fictional twins and word choices.
// This isolates the incremental effect of the additional ten observations.
const samples={
  en:{voiceTwins:['lemme double check that','idk if that works yet','do you want the other one??'],
    voiceLexicon:['“lemme” for “let me” en','Avoid “certainly”']},
  es:{voiceTwins:['q te apetece??','me lo miras porfa?','todavía no lo tengo claro'],
    voiceLexicon:['“q” for “qué” es','Avoid “cordialmente”']},
  mixed:{voiceTwins:['fina ne7ke bkra?','ba3d chwe works','ma ba3ref if it fits'],
    voiceLexicon:['“bkra” for “tomorrow” x-arabizi','Avoid “certainly”']}
}

export function printRequest({text,lang},size) {
  if(!sizes.includes(size)||!Object.hasOwn(regional,lang)) throw Error('Unknown size or language')
  const patterns = [...shared,...regional[lang]]
  const input={kind:'translation',primary:lang==='en'?'es':'en',language:lang==='mixed'?'en':lang,text}
  if(size!=='base') {
    input.voicePatterns=patterns.slice(0,size==='small'?10:20)
    Object.assign(input,samples[lang])
  }
  const body=completion(input)
  // Same synthetic mixed-language target as the existing meaning experiment.
  if(lang==='mixed') {
    const system=body.messages[0]
    if(!system.content.includes('into English')) throw Error('Update the mixed target fixture')
    system.content=system.content.replace('into English','into Lebanese Arabizi mixed with English using Latin letters and numerals')
  }
  return {...body,stream:false,max_completion_tokens:128}
}
