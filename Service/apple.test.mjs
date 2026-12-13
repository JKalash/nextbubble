import assert from 'node:assert/strict'
import { generateKeyPairSync, randomBytes, randomUUID, X509Certificate } from 'node:crypto'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { after, test } from 'node:test'
import { rootCertificates } from 'node:tls'
import { jwtVerify, SignJWT } from 'jose'
import { APIError, SignedDataVerifier, Status, VerificationException, VerificationStatus } from '@apple/app-store-server-library'
import { apple } from './apple.mjs'
import { once } from 'node:events'
import { readFile } from 'node:fs/promises'
import pg from 'pg'
import { store as database } from './store.mjs'
import { api as service } from './http.mjs'

const tmp = mkdtempSync(join(tmpdir(), 'apple-test-'))
after(() => rmSync(tmp, { recursive: true, force: true }))
const ec = () => generateKeyPairSync('ec', { namedCurve: 'prime256v1' })
const signIn = ec(), store = ec(), purchaseKey = ec()
const id = generateKeyPairSync('rsa', { modulusLength: 2048 })
const root = new X509Certificate(rootCertificates[0]).raw
writeFileSync(join(tmp, 'root.cer'), root)
for (const [name, pair] of [['auth', signIn], ['store', store]]) {
  writeFileSync(join(tmp, name), pair.privateKey.export({ type: 'pkcs8', format: 'pem' }))
}
const bundle = 'com.example.test'
const env = {
  APPLE_BUNDLE_ID: bundle, APPLE_TEAM_ID: 'test-team',
  APPLE_SIGN_IN_KEY_ID: 'test-auth-key', APPLE_SIGN_IN_KEY_FILE: join(tmp, 'auth'),
  APPLE_STORE_KEY_FILE: join(tmp, 'store'), APPLE_STORE_KEY_ID: 'test-store-key',
  APPLE_STORE_ISSUER_ID: 'test-store-issuer', APPLE_STORE_APP_ID: '12345',
  APPLE_PRODUCT_ID: 'test.monthly', APPLE_STORE_ENVIRONMENT: 'Production',
  APPLE_ROOT_CA_FILES: join(tmp, 'root.cer')
}

const auth = 'https://appleid.apple.com'
const signInRequest = { code: 'fake-code', nonce: randomUUID() }
const refreshToken = 'synthetic-refresh'
const denied = { message: 'Apple verification failed' }
const token = (overrides = {}, key = id.privateKey) => new SignJWT({
  sub: 'person', aud: bundle, iss: auth, nonce: signInRequest.nonce, email: 'ignored@example.invalid',
  iat: Math.floor(Date.now() / 1000), exp: Math.floor(Date.now() / 1000) + 60, ...overrides
}).setProtectedHeader({ alg: 'RS256', kid: 'test-id' }).sign(key)

function mockSignIn(t, respond) {
  t.mock.method(globalThis, 'fetch', async (url, options) => {
    if (String(url) === auth + '/auth/keys') {
      return Response.json({ keys: [{ ...id.publicKey.export({ format: 'jwk' }), kid: 'test-id' }] })
    }
    assert.equal(options.method, 'POST')
    assert.equal(options.redirect, 'error')
    assert.ok(options.signal)
    const { client_secret, client_id, ...params } = Object.fromEntries(options.body)
    assert.equal(client_id, bundle)
    const { protectedHeader } = await jwtVerify(client_secret, signIn.publicKey, {
      issuer: env.APPLE_TEAM_ID, subject: bundle, audience: auth, algorithms: ['ES256']
    })
    assert.equal(protectedHeader.kid, env.APPLE_SIGN_IN_KEY_ID)
    return respond(url, params)
  })
}

const accountID = randomUUID()
const originalID = '10000001234'
const ends = Date.now() + 3600000
const transaction = {
  type: 'Auto-Renewable Subscription', inAppOwnershipType: 'PURCHASED', bundleId: bundle,
  environment: 'Production', productId: env.APPLE_PRODUCT_ID, appAccountToken: accountID.toUpperCase(),
  originalTransactionId: originalID, transactionId: '10000001235', expiresDate: ends
}
const x5c = Array(3).fill(root.toString('base64'))
const jws = (claims, key = purchaseKey.privateKey) => new SignJWT(claims)
  .setProtectedHeader({ alg: 'ES256', x5c }).sign(key)
const proof = await jws({ ...transaction, transactionId: originalID, expiresDate: 1 })
const purchase = { transaction: proof, accountID }

test('Sign in verifies a native Apple code exchange, returns only subject and refresh token', async t => {
  mockSignIn(t, async (url, params) => {
    assert.equal(url, auth + '/auth/token')
    assert.deepEqual(params, { grant_type: 'authorization_code', code: signInRequest.code })
    return Response.json({ id_token: await token(), refresh_token: refreshToken })
  })
  const identity = apple({ ...env, APPLE_PRODUCT_ID: '' })
  assert.deepEqual(await identity.signIn(signInRequest), { subject: 'person', refreshToken })
  await assert.rejects(identity.subscription({ transaction: 'sample', accountID: randomUUID() }), denied)
})

test('Wrong challenge, signature, audience, issuer, expiration, age or missing identity fail closed', async t => {
  let response
  mockSignIn(t, () => Response.json(response))
  const api = apple(env)
  for (const claims of [
    { nonce: 'another-challenge' }, { nonce: undefined }, { aud: 'wrong-app' }, { iss: 'other' },
    { exp: 1 }, { exp: undefined }, { iat: 1 }, { sub: '' }
  ]) {
    response = { id_token: await token(claims), refresh_token: refreshToken }
    await assert.rejects(api.signIn(signInRequest), denied)
  }
  response = { id_token: await token({}, generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey),
    refresh_token: refreshToken }
  await assert.rejects(api.signIn(signInRequest), denied)
  response = { id_token: await token() }
  await assert.rejects(api.signIn(signInRequest), denied)
})

test('Revocation signs a dedicated request and never surfaces Apple error details', async t => {
  let ok = true
  mockSignIn(t, (url, params) => {
    assert.equal(url, auth + '/auth/revoke')
    assert.deepEqual(params, { token_type_hint: 'refresh_token', token: refreshToken })
    return ok ? new Response(null) : Response.json({ error: refreshToken }, { status: 400 })
  })
  const api = apple(env)
  await api.revoke(refreshToken)
  ok = false
  await assert.rejects(api.revoke(refreshToken), denied)
})

test('revocation accepts only token-specific terminal errors and retries client failures',async t=>{
  let reason
  mockSignIn(t,()=>Response.json({error:reason},{status:400}))
  const api = apple(env)
  for (reason of ['invalid_token','invalid_grant']) await api.revoke(refreshToken)
  for (reason of ['invalid_client','invalid_request','unrecognized']) await assert.rejects(api.revoke(refreshToken),denied)
})

function mockStore(t, result) {
  // Replace only chain trust and network I/O. Exercise the real SDK's JWS, API and key handling.
  t.mock.method(SignedDataVerifier.prototype, 'verifyCertificateChain', async function () {
    assert.equal(this.enableOnlineChecks, true)
    return purchaseKey.publicKey
  })
  return t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(String(url).split('?')[0], 'https://api.storekit.apple.com/inApps/v1/subscriptions/' + originalID)
    assert.equal(options.redirect, 'error')
    assert.ok(options.signal)
    const { payload } = await jwtVerify(options.headers.Authorization.slice(7), store.publicKey, {
      issuer: env.APPLE_STORE_ISSUER_ID, audience: 'appstoreconnect-v1', algorithms: ['ES256']
    })
    assert.equal(payload.bid, bundle)
    const item = {
      originalTransactionId: originalID, status: Status.ACTIVE,
      signedTransactionInfo: await jws(transaction), ...result
    }
    return Response.json({ appAppleId: Number(env.APPLE_STORE_APP_ID), bundleId: bundle,
      environment: 'Production', data: [{ lastTransactions: [item] }] })
  })
}

test('Configuration rejects unverified StoreKit environments and unsigned JWS', async t => {
  for (const environment of ['Xcode', 'LocalTesting', '']) {
    assert.throws(() => apple({ ...env, APPLE_STORE_ENVIRONMENT: environment }))
  }
  assert.throws(() => apple({ ...env, APPLE_STORE_APP_ID: '' }))
  const fake = t.mock.method(globalThis, 'fetch', () => assert.fail('Unexpected request'))
  await assert.rejects(apple(env).subscription({ transaction: 'unsigned', accountID }), denied)
  assert.equal(fake.mock.callCount(), 0)
})

test('Only a matching purchase may query StoreKit. A stale proof uses the latest signed renewal', async t => {
  const calls = mockStore(t, {})
  const api = apple(env)
  for (const fields of [
    { environment: 'Sandbox' }, { bundleId: 'another.app' }, { productId: 'other' },
    { appAccountToken: randomUUID() }, { appAccountToken: undefined }, { type: 'Consumable' },
    { inAppOwnershipType: 'FAMILY_SHARED' }, { originalTransactionId: undefined }
  ]) {
    await assert.rejects(api.subscription({ accountID, transaction: await jws({ ...transaction, ...fields }) }), denied)
  }
  await assert.rejects(api.subscription({ accountID, transaction: await jws(transaction, store.privateKey) }), denied)
  assert.equal(calls.mock.callCount(), 0)
  assert.deepEqual(await api.subscription(purchase), { originalID, expiresAt: new Date(ends) })
  assert.equal(calls.mock.callCount(), 1)
})

test('Temporary App Store and certificate failures permit retry without exposing purchase data', async t => {
  const calls = mockStore(t, {})
  const api = apple(env)
  const retryable = { message: 'Apple verification failed', retryable: true }
  for (const [status, errorCode] of [[429], [503], [404, APIError.ORIGINAL_TRANSACTION_ID_NOT_FOUND_RETRYABLE]]) {
    calls.mock.mockImplementation(async () => Response.json({ errorCode, errorMessage: originalID }, { status }))
    await assert.rejects(api.subscription(purchase), retryable)
  }
  calls.mock.mockImplementation(async () => { throw new Error(originalID) })
  await assert.rejects(api.subscription(purchase), retryable)
  calls.mock.mockImplementation(async () => new Response(null, { status: 400 }))
  await assert.rejects(api.subscription(purchase), error => error.message === 'Apple verification failed' && !error.retryable)
  t.mock.method(SignedDataVerifier.prototype, 'verifyAndDecodeTransaction', async () => {
    throw new VerificationException(VerificationStatus.RETRYABLE_VERIFICATION_FAILURE, new Error(originalID))
  })
  await assert.rejects(api.subscription(purchase), retryable)
})

test('Status changes override old proofs, including revocation, billing retry and billing grace', async t => {
  const item = {}
  mockStore(t, item)
  const api = apple(env)
  const refresh = () => api.refreshSubscription({ originalID, accountID })
  for (item.status of [Status.REVOKED, Status.EXPIRED, Status.BILLING_RETRY]) {
    assert.equal((await refresh()).expiresAt.getTime(), 0)
  }
  item.status = Status.ACTIVE
  for (const change of [{ revocationDate: Date.now() }, { isUpgraded: true }]) {
    item.signedTransactionInfo = await jws({ ...transaction, ...change })
    assert.equal((await refresh()).expiresAt.getTime(), 0)
  }
  item.signedTransactionInfo = await jws({ ...transaction, expiresDate: 1 })
  item.status = Status.BILLING_GRACE_PERIOD
  await assert.rejects(refresh(), denied)
  item.signedRenewalInfo = await jws({ productId: env.APPLE_PRODUCT_ID, environment: 'Production',
    originalTransactionId: originalID, gracePeriodExpiresDate: ends })
  assert.equal((await refresh()).expiresAt.getTime(), ends)
})

test('Missing, conflicting, expired or untrusted renewal data cannot grant fresh time', async t => {
  const item = {}
  mockStore(t, item)
  const api = apple(env)
  for (const fields of [
    { appAccountToken: randomUUID() }, { originalTransactionId: 'other' }, { productId: 'other' },
    { expiresDate: undefined }
  ]) {
    item.signedTransactionInfo = await jws({ ...transaction, ...fields })
    await assert.rejects(api.subscription(purchase), denied)
  }
  item.signedTransactionInfo = await jws(transaction, store.privateKey)
  await assert.rejects(api.subscription(purchase), denied)
  item.signedTransactionInfo = proof
  assert.equal((await api.subscription(purchase)).expiresAt.getTime(), 1)
  item.originalTransactionId = 'other'
  await assert.rejects(api.subscription(purchase), denied)
})

test('External Apple revocation and deletion events verify against the app and preserve replay metadata', async t => {
  mockSignIn(t, () => assert.fail('Only signing keys are needed'))
  const api = apple(env)
  const now = Math.floor(Date.now() / 1000)
  const event = { type: 'consent-revoked', sub: 'person', event_time: now }
  const claims = { jti: 'notification', events: event, exp: undefined, sub: undefined, nonce: undefined }
  const verify = async fields => api.verifyNotification({ payload: await token({ ...claims, ...fields }) })
  const expected = { type: 'consent-revoked', subject: 'person', eventID: claims.jti, occurredAt: new Date(now * 1000) }
  assert.deepEqual(await verify({}), expected)
  for (const type of ['account-delete', 'account-deleted']) {
    assert.deepEqual(await verify({ events: JSON.stringify({ ...event, type, event_time: now * 1000 }) }),
      { ...expected, type: 'account-delete' })
  }
  assert.equal(await verify({ events: { ...event, type: 'email-disabled' } }), null)
  for (const invalid of [
    { iss: 'other' }, { aud: 'other' }, { iat: 1 }, { jti: undefined }, { events: undefined },
    { events: '{' }, { events: { ...event, sub: '' } }, { events: { ...event, event_time: now + 120 } }
  ]) {
    await assert.rejects(verify(invalid), denied)
  }
  const key = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey
  await assert.rejects(api.verifyNotification({ payload: await token(claims, key) }), denied)
})

test('Inline Apple sign-in key works without a file and rejects malformed or ambiguous configuration', async t => {
  const { APPLE_SIGN_IN_KEY_FILE, ...inline } = env
  const pem = signIn.privateKey.export({ type: 'pkcs8', format: 'pem' })
  inline.APPLE_SIGN_IN_KEY_BASE64 = Buffer.from(pem).toString('base64')
  mockSignIn(t, async () => Response.json({ id_token: await token(), refresh_token: refreshToken }))
  assert.deepEqual(await apple(inline).signIn(signInRequest), { subject:'person', refreshToken })
  assert.throws(() => apple({ ...inline, APPLE_SIGN_IN_KEY_FILE }), /Set only one/)
  for (const value of ['', inline.APPLE_SIGN_IN_KEY_BASE64 + '?', Buffer.from('fake key').toString('base64')]) {
    assert.throws(() => apple({ ...inline, APPLE_SIGN_IN_KEY_BASE64:value }),
      { message:'Invalid APPLE_SIGN_IN_KEY_BASE64' })
  }
})

test('ambiguous token errors carry a sanitized retry signal',async t=>{
  let status
  mockSignIn(t,async ()=>{
    if (!status) throw new Error(refreshToken)
    return new Response(refreshToken,{status})
  })
  const api = apple(env)
  for (status of [undefined,429,500,503,400,401]) {
    await assert.rejects(api.refreshIdentity(refreshToken),error=>{
      assert.equal(error.message, denied.message)
      assert.equal(error.retryable,true)
      assert.ok(!JSON.stringify(error).includes(refreshToken))
      return true
    })
  }
})

test('only explicit token rejections end a refresh and cannot complete a sign-in',async t=>{
  let reason
  mockSignIn(t,()=>Response.json({error:reason},{status:400}))
  const api = apple(env)
  for (reason of ['invalid_token','invalid_grant']) {
    assert.equal(await api.refreshIdentity(refreshToken),null)
    await assert.rejects(api.signIn(signInRequest),error=>error.message===denied.message && !error.retryable)
  }
  for (reason of ['invalid_client','invalid_request','unrecognized']) {
    await assert.rejects(api.refreshIdentity(refreshToken),{...denied,retryable:true})
    await assert.rejects(api.signIn(signInRequest),{...denied,retryable:true})
  }
})

test('daily identity refresh requires a signed identity for this app',async t=>{
  let aud = bundle
  mockSignIn(t,async (url,params)=>{
    assert.equal(url,auth+'/auth/token')
    assert.deepEqual(params,{grant_type:'refresh_token',refresh_token:refreshToken})
    return Response.json({id_token:await token({nonce:undefined,aud})})
  })
  const api = apple(env)
  assert.equal(await api.refreshIdentity(refreshToken),'person')
  aud = 'another-app'
  await assert.rejects(api.refreshIdentity(refreshToken),denied)
})

test('a signing-key outage permits event redelivery without trusting an unverified notification',async t=>{
  let available = false
  const local = globalThis.fetch
  t.mock.method(globalThis,'fetch',async url=>{
    assert.equal(String(url),auth+'/auth/keys')
    if (!available) return new Response('unavailable',{status:503})
    return Response.json({keys:[{...id.publicKey.export({format:'jwk'}),kid:'test-id'}]})
  })
  const applied = []
  const server = service({db:{revoked:async event=>applied.push(event)},identity:apple(env)})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>server.shutdown())
  const event = {type:'consent-revoked',sub:'person',event_time:Date.now()}
  const payload = await token({jti:'key-outage',events:event})
  const send = value=>local('http://127.0.0.1:'+server.address().port+'/v1/apple-events',{
    method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({payload:value})
  })
  const interrupted = await send(payload)
  assert.equal(interrupted.status,503)
  assert.deepEqual(await interrupted.json(),{error:'temporarily_unavailable'})
  assert.equal(applied.length,0)
  available = true
  const wrongAudience = await token({jti:'wrong',events:event,aud:'another-app'})
  assert.equal((await send(wrongAudience)).status,401)
  const unknownKey = await new SignJWT({jti:'wrong-key',events:event})
    .setProtectedHeader({alg:'RS256',kid:'unknown'}).sign(id.privateKey)
  assert.equal((await send(unknownKey)).status,401)
  assert.equal(applied.length,0)
  assert.equal((await send(payload)).status,200)
  assert.deepEqual(applied.map(e=>e.eventID),['key-outage'])
})

const socket = process.env.NB_TEST_SOCKET
test('an inconclusive Apple check blocks inference without ending either device session',
  {skip:!socket,timeout:15000},async t=>{
    assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
    const pool = new pg.Pool({host:socket,database:'postgres',options:'-c search_path=apple_refresh_tests'})
    t.after(()=>pool.end())
    await pool.query('CREATE SCHEMA apple_refresh_tests')
    await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
    const db = database(pool,randomBytes(32),{free:{reply:3},global:10,salesEnabled:false})
    const login = ()=>db.signIn({subject:'person',refreshToken})
    const first = await login(), second = await login()
    const age = ()=>pool.query("UPDATE accounts SET verified_at=now()-interval '25 hours'")
    const local = globalThis.fetch
    let response, generations = 0
    mockSignIn(t,()=>response())
    const identity = apple({...env,APPLE_PRODUCT_ID:''})
    const server = service({db,identity,generate:async()=>{generations++;throw Error()}})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    t.after(()=>server.shutdown())
    const endpoint = 'http://127.0.0.1:'+server.address().port+'/v1/'
    const request = (session,assist=false)=>local(endpoint+(assist?'assist':'account'),{
      method:assist?'POST':'GET',signal:AbortSignal.timeout(3000),
      headers:{authorization:'Bearer '+session,'content-type':'application/json','idempotency-key':randomUUID()},
      body:assist?JSON.stringify({kind:'reply',primary:'en',language:'en',history:[{speaker:'them',text:'Coming?'}]}):undefined
    })
    const exchange = nonce=>local(endpoint+'sign-in',{
      method:'POST',headers:{'content-type':'application/json'},
      body:JSON.stringify({code:signInRequest.code,nonce})
    })
    response = ()=>Response.json({error:'invalid_client'},{status:400})
    const nonce = await db.challenge()
    const unavailable = await exchange(nonce)
    assert.equal(unavailable.status,503)
    assert.deepEqual(await unavailable.json(),{error:'temporarily_unavailable'})
    assert.deepEqual(await (await exchange(nonce)).json(),{error:'invalid_challenge'})
    response = ()=>Response.json({error:'invalid_grant'},{status:400})
    const rejected = await exchange(await db.challenge())
    assert.equal(rejected.status,401)
    assert.deepEqual(await rejected.json(),{error:'apple_sign_in'})

    await age()
    for (response of [
      ()=>Response.json({error:'invalid_client'},{status:400}),
      ()=>new Response('{'),
      ()=>Response.json({id_token:'unverified'}),
      async()=>Response.json({id_token:await token({aud:'wrong-app'})})
    ]) {
      const blocked = await request(first,true)
      assert.equal(blocked.status,503)
      assert.deepEqual(await blocked.json(),{error:'temporarily_unavailable'})
      assert.equal((await request(second)).status,503)
    }
    assert.equal(generations,0)
    assert.equal((await pool.query('SELECT 1 FROM usage')).rowCount,0)
    response = async()=>Response.json({id_token:await token()})
    for (const session of [first,second]) {
      const recovered = await request(session)
      assert.equal(recovered.status,200)
      assert.equal((await recovered.json()).remaining.reply,3)
    }
    await age()
    response = ()=>Response.json({error:'invalid_grant'},{status:400})
    assert.equal((await request(first,true)).status,401)
    response = async()=>Response.json({id_token:await token()})
    assert.equal((await request(second)).status,401)
    assert.equal(generations,0)
  })
