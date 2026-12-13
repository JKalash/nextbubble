// Loopback-only synthetic providers for a disposable iOS contract test. Excluded from the image.
import { readFile,writeFile } from 'node:fs/promises'
import { randomBytes } from 'node:crypto'
import { once } from 'node:events'
import pg from 'pg'
import { store } from './store.mjs'
import { api } from './http.mjs'

const socket = process.env.NB_TEST_SOCKET
if (!/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/.test(socket)) throw Error('Run via check.sh')
const database = process.argv[2]
if (!['ios_contract','ios_billing'].includes(database)) throw Error('Run via check.sh')
const billing = database === 'ios_billing'
const pool = new pg.Pool({host:socket,database})
await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
const free = {reply:3,guidance:1,translation:2}
const plus = billing ? {reply:10,guidance:3,translation:10} : free
const productID = billing ? 'invalid.billing.test.plus' : undefined
const db = store(pool,randomBytes(32),{free,plus,global:100,salesEnabled:billing})
const continueTranslation = Promise.withResolvers()
const retryReply = Promise.withResolvers()
let damageReply = true, interruptTranslation = true
// Age only the two daily-verification fixtures, after the normal login
// has committed. The initial free account response reads status directly.
const dailyChecks = new Set(['synthetic-overdue','synthetic-rejected'])
const signIn = db.signIn
db.signIn = async user=>{
  const token = await signIn(user)
  if (dailyChecks.has(user.subject)) {
    const {id} = await db.account(token)
    await pool.query("UPDATE accounts SET verified_at=now()-interval '25 hours' WHERE id=$1",[id])
  }
  return token
}
let identityInterrupted = false
const identity = {
  async refreshIdentity(grant) {
    if (grant === 'synthetic-rejected') return null
    if (grant !== 'synthetic-overdue') throw Error()
    if (!identityInterrupted) {
      identityInterrupted = true
      throw Error('Interrupted identity response')
    }
    return grant
  },
  async signIn({code}) {
    if (!billing && dailyChecks.has(code)) return {subject:code,refreshToken:code}
    if (billing && code === 'synthetic-other') return {subject:'another-user',refreshToken:'test'}
    if (!billing && (code === 'synthetic-stream' || code === 'synthetic-resume')) {
      if (code === 'synthetic-resume') continueTranslation.resolve()
      return {subject:'interrupted-stream',refreshToken:'test'}
    }
    if (code === 'synthetic-reactions') return {subject:'reactions',refreshToken:'test'}
    if (code === 'synthetic-wording') return {subject:'wording',refreshToken:'test'}
    if (code === 'synthetic-recovery') return {subject:'retry-both',refreshToken:'test'}
    if (code === 'synthetic-long') return {subject:'long-messages',refreshToken:'test'}
    if (code === 'synthetic-gap') return {subject:'gap',refreshToken:'test'}
    if (code === 'synthetic-mixed') return {subject:'mixed-bubbles',refreshToken:'test'}
    if (code === 'synthetic-last-use') return {subject:'last-use',refreshToken:'test'}
    if (code !== 'synthetic-only') throw Error()
    return {subject:'test-user',refreshToken:'test'}
  },
  async revoke() {}
}
async function generate(body, signal) {
  const input = JSON.parse(body.messages[1].content)
  // The keyboard has seen the translation prefix by the time the test
  // retries the damaged reply. Only then interrupt the first translation.
  if (!billing && (input.text ?? input.history?.at(-1)?.text) === '¿Te viene bien mañana a las ocho?') {
    if (input.kind === 'translation') {
      const frame = (content,finish_reason=null)=>'data: '+JSON.stringify({choices:[{delta:{content},finish_reason}]})+'\n\n'
      if (!interruptTranslation) return new Response(frame('Does tomorrow at eight work?','stop'))
      interruptTranslation = false
      let sent = false
      return new Response(new ReadableStream({async pull(controller){
        if (!sent) {
          sent = true
          controller.enqueue(Buffer.from(frame('Does tomorrow')))
          return
        }
        await Promise.race([retryReply.promise,once(signal,'abort')])
        signal.throwIfAborted()
        controller.enqueue(Buffer.from(frame('👋'.repeat(16384),'stop')))
        controller.close()
      }}))
    }
    const replies = [['¿Dónde?', 'Where?'],['Te confirmo luego','I’ll confirm later'],['No puedo','I can’t']]
      .map(([reply,meaning])=>({style:'Option',reply,meaning}))
    const content = JSON.stringify({read:'Tomorrow at 8?',next_move:'Check the time',replies})
    const bytes = Buffer.from(JSON.stringify({choices:[{finish_reason:'stop',message:{content}}]}))
    if (damageReply) {
      damageReply = false
      bytes[bytes.indexOf('8')] = 0xff
    } else {
      retryReply.resolve()
    }
    return new Response(bytes)
  }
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
    if (!billing && input.text === '¿Un café mañana?') {
      // Wait until Swift has seen the prefix, signed out and requested a
      // new login. Only the server knows the old session has ended.
      const bytes = new TextEncoder()
      return new Response(new ReadableStream({async start(controller) {
        controller.enqueue(bytes.encode(frame({delta:{content:'Coffee'}})))
        await Promise.race([continueTranslation.promise,once(signal,'abort')])
        signal.throwIfAborted()
        controller.enqueue(bytes.encode(frame({delta:{content:' tomorrow?'},finish_reason:'stop'})))
        controller.close()
      }}))
    }
    if (input.text === 'vacío') return new Response(frame({delta:{content:'\u200d\u2060'},finish_reason:'stop'}))
    if (input.text === 'mixto') {
      return new Response(frame({delta:{content:'\u200f'}})+
        frame({delta:{content:'أهلا\u0085cafe\u0301\u2028👨‍👧‍👦\u2029ma3 mum'},finish_reason:'stop'}))
    }
    if (input.text !== '¿Un café?') throw Error()
    const bytes = frame({delta:{content:'Cof'}})+frame({delta:{content:'fee?'}})+frame({delta:{},finish_reason:'stop'})
    return new Response(bytes+'data: [DONE]\n\n')
  }
  if (input.history.at(-1)?.text === 'Can we reschedule the studio session?') {
    // Observe the final provider prompt. Never echo or log the underlying edit pairs.
    const active = body.messages[0].content.includes('rarely use emoji')
    if (/marigolds|dahlias|😅|❤️/u.test(JSON.stringify(body)) ||
        JSON.stringify(input.styleHints ?? []) !== JSON.stringify(active ? ['rarely use emoji'] : [])) throw Error()
    const content = JSON.stringify({read:active ? 'Fewer emoji' : 'No reaction preference',next_move:'Check',
      replies:['Let me check','What time?','I can’t'].map(reply=>({style:'short',reply,meaning:''}))})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  if (input.history.at(-1)?.text === 'Can you cover the early shift?') {
    // Observe the actual provider payload without echoing any example text.
    if (body.messages[1].content.includes('excluded') || input.personal.length > 1 ||
        input.examples.length > 1 || (input.personal.length && input.personal[0] !== 'ma3 mum') ||
        (input.examples.length && input.examples[0] !== 'let me check')) throw Error()
    const read = input.personal.length && input.examples.length ? 'Original wording'
      : input.examples.length ? 'General only' : input.personal.length ? 'Personal only' : 'No examples'
    const content = JSON.stringify({read,next_move:input.kind,
      replies:['Let me check','What time?','I can’t'].map(reply=>({style:'short',reply,meaning:''}))})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  if (input.history.at(-1)?.text.endsWith('Friday 8pm')) {
    const expected = ['Monday 5pm','Friday 5pm','Friday 7pm','Friday 8pm']
    if (input.history.length !== expected.length || input.history.some((turn,i)=>
      turn.speaker !== 'them' || turn.text !== '👍🏽'.repeat(2995) + expected[i])) throw Error()
    const content = JSON.stringify({read:expected.at(-1),next_move:input.kind,
      replies:['Let me check','Where on Friday?','I can’t at eight'].map(reply=>({style:'short',reply,meaning:''}))})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  if (input.history.at(-1)?.text === 'I can bring it') {
    const expected = [
      ['me','I have the tickets',undefined],
      ['me','cancel the trip?',undefined],
      ['them','I can bring it',true]
    ]
    const rows = input.history.map(t=>[t.speaker,t.text,t.gapBefore])
    if (JSON.stringify(rows) !== JSON.stringify(expected) || input.screenTurns !== 2 ||
        !body.messages[0].content.includes('gapBefore') || JSON.stringify(body).includes('private question')) throw Error()
    const content = JSON.stringify({read:'Something is missing.',next_move:input.kind,
      replies:['what can you bring?', 'want to call?', 'I’ll check'].map(reply=>({style:'short',reply,meaning:''}))})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  if (input.history.at(-1)?.text === 'dont wait 3layye') {
    if (input.mixed !== true || input.language !== 'en' ||
        !body.messages[0].content.includes('nonempty plain-language meaning')) throw Error()
    const expected = [['me','should we wait?'],['them','ma ra7 2e2dar abel l 8'],['them','dont wait 3layye']]
    if (JSON.stringify(input.history.map(t=>[t.speaker,t.text])) !== JSON.stringify(expected)) throw Error()
    const replies = [
      {style:'Confirm',reply:'ok khalas mnebda',meaning:'OK, we’ll start'},
      {style:'Ask',reply:'text me when you arrive?',meaning:'Text me when you arrive?'},
      {style:'Offer',reply:'want us to save a seat?',meaning:'Want us to save a seat?'}
    ]
    if (input.intent === 'test missing meaning') replies[0].meaning = ''
    const content = JSON.stringify({read:'Not before 8. Start without them.',next_move:input.kind,replies})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }
  if (input.mixed) {
    if (input.language !== 'en' || !body.messages[0].content.includes('nonempty plain-language meaning')) throw Error()
    const content = JSON.stringify({read:"They can't make it before 8.",next_move:'Acknowledge',
      replies:['ok no worries','merci','ok'].map((reply,i)=>({style:'short',reply,meaning:['Okay, no worries','Thanks','Okay'][i]}))})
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

// The Xcode verifier decodes simulator data without Apple certificate trust.
// This adapter exists only in this loopback process, never in the service image.
if (billing) {
  const {Environment,SignedDataVerifier,Type,InAppOwnershipType} = await import('@apple/app-store-server-library')
  const verifier = new SignedDataVerifier([],false,Environment.XCODE,'org.nextbubble.offline-billing-tests')
  const chains = new Map()
  identity.subscription = async ({transaction,accountID})=>{
    const item = await verifier.verifyAndDecodeTransaction(transaction)
    if (item.environment !== Environment.XCODE || item.productId !== productID ||
        item.appAccountToken?.toLowerCase() !== accountID ||
        item.type !== Type.AUTO_RENEWABLE_SUBSCRIPTION || item.inAppOwnershipType !== InAppOwnershipType.PURCHASED ||
        !item.originalTransactionId || !item.transactionId || !Number.isSafeInteger(item.expiresDate)) {
      throw Error('Unexpected Xcode purchase')
    }
    const originalID = item.originalTransactionId
    const earlier = chains.get(originalID)
    if (earlier && earlier.appAccountToken !== item.appAccountToken) throw Error()
    if (!earlier || item.purchaseDate > earlier.purchaseDate ||
        (item.transactionId === earlier.transactionId && item.revocationDate)) chains.set(originalID,item)
    const current = chains.get(originalID)
    return {originalID,expiresAt:new Date(current.revocationDate ? 0 : current.expiresDate)}
  }
}
const server = api({identity,db,generate,plus,productID})
server.listen(0,'127.0.0.1')
await once(server,'listening')
await writeFile(socket+'/'+database+'.port',String(server.address().port))
process.once('SIGTERM',()=>{
  server.shutdown().then(()=>pool.end())
  server.closeAllConnections()
})
