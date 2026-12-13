// Feed this script over stdin only to check-image.sh's isolated test container.
// Import the unmodified production entrypoint. Replace external fetches only.
// The test has no Internet route, mounted host files or real credentials.
import assert from 'node:assert/strict'
import { generateKeyPairSync, randomUUID } from 'node:crypto'
import { SignJWT } from 'jose'

assert.equal(process.cwd(),'/app')
assert.equal(process.env.NB_STAGE,'eu-staging')
assert.equal(process.env.NB_LOGIN_INGRESS,'private-alb')
assert.equal(process.env.OPENAI_API_KEY,'synthetic')
assert.equal(process.env.APPLE_BUNDLE_ID,'org.example.offline')
assert.equal(new URL(process.env.DATABASE_URL).hostname,'nb-db')
assert.equal(new URL(process.env.DATABASE_URL).username,'nb_runtime')
const timeout = setTimeout(()=>{ console.error('Packaged session timed out'); process.exit(1) },60000)
timeout.unref()

const issuer = 'https://appleid.apple.com'
const key = generateKeyPairSync('rsa',{modulusLength:2048})
let nonce, calls = 0, interrupt
let interruptTranslation = true
const firstAttempt = Promise.withResolvers()
const outage = Promise.withResolvers()
const local = globalThis.fetch
globalThis.fetch = async (url,options)=>{
  if (String(url) === issuer+'/auth/keys') {
    return Response.json({keys:[{...key.publicKey.export({format:'jwk'}),kid:'synthetic'}]})
  }
  assert.equal(options.method,'POST')
  assert.equal(options.redirect,'error')
  if (String(url) === issuer+'/auth/token') {
    assert.equal(options.body.get('code'),'test-exchange')
    const jwt = await new SignJWT({nonce}).setSubject('test-person').setIssuer(issuer)
      .setAudience(process.env.APPLE_BUNDLE_ID).setIssuedAt().setExpirationTime('2m')
      .setProtectedHeader({alg:'RS256',kid:'synthetic'}).sign(key.privateKey)
    return Response.json({id_token:jwt,refresh_token:'synthetic-refresh'})
  }
  if (String(url) === issuer+'/auth/revoke') {
    assert.equal(options.body.get('token'),'synthetic-refresh')
    firstAttempt.resolve()
    // Hold the response until the caller has confirmed deletion locally.
    return outage.promise
  }

  assert.equal(String(url),'https://eu.api.openai.com/v1/chat/completions')
  const body = JSON.parse(options.body)
  assert.equal(body.store,false)
  const input = JSON.parse(body.messages[1].content)
  calls++
  if (input.kind === 'translation') {
    assert.equal(body.stream,true)
    assert.equal(input.text,'¿Un café?')
    if (interruptTranslation) {
      interruptTranslation = false
      return new Response(new ReadableStream({start(controller) {
        controller.enqueue(Buffer.from('data: {"choices":[{"delta":{"content":"Coff"}}]}\n\n'))
        interrupt = ()=>controller.error(new Error('synthetic interruption'))
      }}))
    }
    const frame = JSON.stringify({choices:[{delta:{content:'Coffee?'},finish_reason:'stop'}]})
    return new Response('data: '+frame+'\n\n')
  }
  assert.equal(input.kind,'reply')
  // During a rolling upgrade the same service must handle both client formats.
  if (calls === 1) {
    assert.deepEqual(input.history,[{speaker:'them',text:'Coffee?'}])
    assert.doesNotMatch(body.messages[0].content,/gapBefore/)
  } else {
    assert.deepEqual(input.history,[
      {speaker:'me',text:'I finish at five.'},
      {speaker:'them',text:'Coffee?',gapBefore:true}
    ])
    assert.match(body.messages[0].content,/gapBefore.*Never join phrases across a gap/)
  }
  const texts = calls === 1 ? ['no','NO!','maybe'] : ['let me check','maybe later','no thanks']
  const content = JSON.stringify({read:'Coffee?',next_move:'Check',
    replies:texts.map(reply=>({style:'Choice',reply,meaning:''}))})
  const response = {choices:[{finish_reason:'stop',message:{content}}]}
  if (input.intent === 'check the time') {
    // A broken byte inside an otherwise valid field must not spend the
    // last reply or become a replacement character on the phone.
    const bytes = Buffer.from(JSON.stringify(response))
    bytes[bytes.indexOf('maybe later')] = 0xff
    return new Response(bytes)
  }
  return Response.json(response)
}

await import('./server.mjs')
try {
  let token
  async function call(path,method='POST',data,status=200) {
    const headers = {'content-type':'application/json','idempotency-key':randomUUID(),'x-forwarded-for':'192.0.2.35'}
    if (token) headers.authorization = 'Bearer '+token
    const response = await local('http://127.0.0.1:8080/v1/'+path,{
      method,headers,body:JSON.stringify(data),redirect:'error',signal:AbortSignal.timeout(10000)
    })
    assert.equal(response.status,status,method+' '+path+' returned '+response.status)
    return response
  }
  nonce = (await (await call('challenge')).json()).nonce
  const login = await (await call('sign-in','POST',{code:'test-exchange',nonce})).json()
  token = login.token
  assert.ok(token && !login.account.paid && !login.account.productID && !login.account.appAccountToken)
  await call('subscription','POST',{},403)
  const reply = {kind:'reply',primary:'en',language:'en',history:[{speaker:'them',text:'Coffee?'}]}
  const remaining = async()=> (await (await call('account','GET')).json()).remaining
  const rejected = await call('assist','POST',reply,502)
  assert.equal((await rejected.json()).error,'repeated_choices')
  assert.equal((await remaining()).reply,1)
  const reviewed = {...reply, history:[
    {speaker:'me',text:'I finish at five.'},
    {...reply.history[0],gapBefore:true}
  ]}
  const damaged = await call('assist','POST',{...reviewed,intent:'check the time'},502)
  assert.deepEqual(await damaged.json(),{error:'incomplete'})
  assert.equal((await remaining()).reply,1)
  const good = await (await call('assist','POST',reviewed)).json()
  assert.equal(JSON.parse(good.choices[0].message.content).replies[1].reply,'maybe later')
  assert.equal((await remaining()).reply,0)
  assert.equal((await (await call('assist','POST',reply,429)).json()).error,'daily_limit')
  const translation = {kind:'translation',primary:'en',language:'en',text:'¿Un café?'}
  const partial = await call('assist','POST',translation)
  const reader = partial.body.getReader()
  assert.match(new TextDecoder().decode((await reader.read()).value),/Coff/)
  interrupt()
  await assert.rejects(reader.read())
  assert.equal((await remaining()).translation,1)
  const stream = await call('assist','POST',translation)
  assert.match(await stream.text(),/Coffee\?[\s\S]*\[DONE\]/)
  assert.equal((await remaining()).translation,0)
  assert.equal(calls,5)
  const deleted = await call('account','DELETE')
  assert.deepEqual(await deleted.json(),{ok:true})
  await firstAttempt.promise
  await call('account','GET',undefined,401)
  // Recreating the account must wait for the pending Apple operation.
  nonce = (await (await call('challenge')).json()).nonce
  await call('sign-in','POST',{code:'test-exchange',nonce},503)
  outage.resolve(new Response(null,{status:503}))
} finally {
  process.emit('SIGTERM')
}
