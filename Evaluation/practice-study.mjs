import {request} from './profile-study.mjs'
// Fixed outputs of VoiceStudyFormatter --practice-cues. No user messages,
// practice transcripts, automatic edit pairs or private examples are read.
export const styles = {
  neutral:['sentence case','short phrasing','use final periods'],
  casual:['lowercase starts','short phrasing','omit final periods','casual abbreviations']
}
export const practiceArms = ['neutral','neutralDemo','casual','casualDemo']

// Editorial examples. Same source, target language and facts for both styles.
// These demonstrate conventions, never an individual's vocabulary.
const library = {
  en:[
    ['no sé si está abierto','I don’t know if it’s open.','idk if it’s open'],
    ['estoy en el autobús ahora mismo','I’m on the bus right now.','on the bus rn'],
    ['puedes enviar la foto por favor?','Can you send the photo please?','can u send the photo pls?']
  ],
  es:[
    ['what a long day','Qué día tan largo.','q día tan largo'],
    ['i also like the red one','También me gusta el rojo.','tmb me gusta el rojo'],
    ['why is the café closed?','Por qué está cerrado el café?','xq está cerrado el café?']
  ],
  mixed:[
    ['i don’t know where the café is','I don’t know wen el café.','idk wen el café'],
    ['i’m still on the bus','Ba3dne on the bus.','ba3dne on the bus'],
    ['can we change the song please?','Fina nghayyer el song please?','fina nghayyer el song pls?']
  ]
}

export function practiceRequest(row,arm) {
  if(!practiceArms.includes(arm)||!Object.hasOwn(library,row.lang)) throw Error('Unsupported practice condition')
  const hints=styles[arm.startsWith('casual')?'casual':'neutral']
  const body=request(row,'base',hints)
  if(arm.endsWith('Demo')){
    const [system,user]=body.messages
    const index=hints.includes('casual abbreviations')?2:1
    const examples=library[row.lang].flatMap(pair=>[
      {role:'user',content:JSON.stringify({...JSON.parse(user.content),text:pair[0]})},
      {role:'assistant',content:pair[index]}
    ])
    body.messages=[system,...examples,user]
  }
  return body
}
