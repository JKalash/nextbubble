// Loopback-only synthetic providers for a disposable iOS contract test. Excluded from the image.
import { readFile,writeFile } from 'node:fs/promises'
import { randomBytes } from 'node:crypto'
import { once } from 'node:events'
import pg from 'pg'
import { store } from './store.mjs'
import { api } from './http.mjs'

const socket = process.env.NB_TEST_SOCKET
if (!/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/.test(socket)) throw Error('Run via check.sh')
const pool = new pg.Pool({host:socket,database:'ios_contract'})
await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
const free = {reply:3,guidance:1,translation:2}
const db = store(pool,randomBytes(32),{free,plus:free,global:100})
const identity = {
  async signIn({code}) {
    if (code === 'synthetic-last-use') return {subject:'last-use',refreshToken:'test'}
    if (code !== 'synthetic-only') throw Error()
    return {subject:'test-user',refreshToken:'test'}
  },
  async revoke() {}
}
async function generate(body, signal) {
  const input = JSON.parse(body.messages[1].content)
  // Hold both providers before any delivery until the real Swift tasks cancel.
  if ((input.text ?? input.history?.at(-1)?.text) === '¿Sigue en pie?') {
    const stop = AbortSignal.any([signal,AbortSignal.timeout(10000)])
    stop.throwIfAborted()
    await once(stop,'abort')
    stop.throwIfAborted()
  }
  if (input.kind === 'translation') {
    if (!body.stream || input.language !== 'en') throw Error()
    const frame = value => 'data: '+JSON.stringify({choices:[value]})+'\n\n'
    if (input.text === 'vacío') return new Response(frame({delta:{content:'\u200d\u2060'},finish_reason:'stop'}))
    if (input.text === 'mixto') {
      return new Response(frame({delta:{content:'\u200f'}})+
        frame({delta:{content:'أهلا\u0085cafe\u0301\u2028👨‍👧‍👦\u2029ma3 mum'},finish_reason:'stop'}))
    }
    if (input.text !== '¿Un café?') throw Error()
    const bytes = frame({delta:{content:'Cof'}})+frame({delta:{content:'fee?'}})+frame({delta:{},finish_reason:'stop'})
    return new Response(bytes+'data: [DONE]\n\n')
  }
  if (input.mixed) {
    if (input.language !== 'en' || !body.messages[0].content.includes('nonempty plain-language meaning')) throw Error()
    const content = JSON.stringify({read:"They can't make it before 8.",next_move:'Acknowledge',
      replies:['ok no worries','merci','ok'].map(reply=>({style:'short',reply,meaning:'OK'}))})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  if (input.history[0].text !== 'working until five' || input.history.at(-1).speaker !== 'them' ||
      input.personal[0] !== 'sure thing' || input.language !== 'es' || body.store !== false) throw Error()
  const answers = input.history.at(-1).text === '¿Opciones repetidas?'
    ? ['Me: Hoy no','¿Otro día?','HOY NO!'] : ['¿Después de las cinco?','¿Otro día?','Hoy no, gracias']
  const meaning = ['After five?','Another day?','Not today, thanks']
  if (input.history.at(-1).text === '¿Sin significado?') meaning[0] = '\u200d'
  const value = { read:input.intent || 'They suggested coffee.',next_move:input.kind,
    replies:answers.map((reply,i)=>({reply,meaning:meaning[i],style:'Option '+i})) }
  return Response.json({choices:[{finish_reason:'stop',message:{content:JSON.stringify(value)}}]})
}

const server = api({identity,db,generate,plus:free})
server.listen(0,'127.0.0.1')
await once(server,'listening')
await writeFile(socket+'/port',String(server.address().port))
process.once('SIGTERM',()=>{
  server.shutdown().then(()=>pool.end())
  server.closeAllConnections()
})
