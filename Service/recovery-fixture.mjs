// Private temporary PostgreSQL fixture for Deployment/rehearse-archive.sh.
// This file is excluded from the runtime image. All grants, accounts and purchases are synthetic.
import assert from 'node:assert/strict'
import {randomBytes,randomUUID} from 'node:crypto'
import {readFile,writeFile} from 'node:fs/promises'
import {once} from 'node:events'
import pg from 'pg'
import {store} from './store.mjs'
import {api} from './http.mjs'

const [socket, phase] = process.argv.slice(2)
assert.match(socket,/^\/tmp\/nb-wal\.[A-Za-z0-9]+$/)
assert.ok(['before','after','verify'].includes(phase))
const file = socket+'/synthetic.json'
const state = phase === 'before' ? {key:randomBytes(32).toString('base64'),tokens:{},ids:{}} :
  JSON.parse(await readFile(file,'utf8'))
const pool = new pg.Pool({host:socket,port:5432,database:'postgres',user:'nb_runtime',max:12,ssl:false})
const free = {reply:2,guidance:1,translation:4}
const plus = {reply:100,guidance:10,translation:300}
const limits = {free,plus,global:10000,salesEnabled:true}
const db = store(pool,Buffer.from(state.key,'base64'),limits)
const {tokens,ids} = state
const users = ['erased','revoked','rejoined','subscriber','expired','signedOut']
const signIn = name=>db.signIn({subject:name,refreshToken:'fake-'+name})
const query = async sql=>(await pool.query(sql)).rows[0]
const purchase = originalID=>({originalID,expiresAt:new Date(Date.now()+3600000)})
const snapshot = async()=>query(`SELECT
  (SELECT count(*)::int FROM accounts) AS accounts,
  (SELECT count(*)::int FROM usage) AS requests,
  (SELECT sum(requests)::int FROM daily_budget) AS total`)

try {
  await db.bind({stage:'global',team:'synthetic',bundle:'org.example.synthetic'})
  if (phase === 'before') {
    for (const name of users) {
      tokens[name] = await signIn(name)
      const user = await db.account(tokens[name])
      ids[name] = user.id
      if (['erased','rejoined','subscriber','expired'].includes(name)) {
        await db.subscription(user,purchase('fake-'+name),await db.beginSubscriptionCheck(user))
      }
    }
    await db.reserve(tokens.erased,randomUUID(),'reply')
    await db.admitLogin('198.51.100.10',300)
    assert.equal((await query('SELECT count(*)::int AS n FROM login_windows')).n,1)
    state.nonce = await db.challenge()
    state.pending = await db.challenge()
    // A population of 10,000 accounts at backup time. No real Apple calls.
    let index = users.length
    await Promise.all(Array.from({length:12},async()=>{
      while (index < 10000) await signIn('synthetic-'+index++)
    }))
    assert.equal((await snapshot()).accounts,10000)
    console.log('PASS  Seeded 10,000 synthetic accounts including four simulated subscriptions')
  } else if (phase === 'after') {
    await db.admitLogin('198.51.100.11',300)
    await db.consume(state.nonce)
    assert.equal(await db.remove(tokens.erased,async()=>{throw new Error('simulated outage')}),false)
    assert.equal((await query('SELECT count(*)::int AS n FROM pending_revocations')).n,1)
    await db.revoked({subject:'revoked',occurredAt:new Date(Date.now()+500)})
    await db.logout(tokens.signedOut)
    assert.ok(await db.remove(tokens.rejoined,async grant=>assert.equal(grant,'fake-rejoined')))
    tokens.newSession = await signIn('rejoined')
    // A delayed older notification must not remove the subsequent sign-in.
    await db.revoked({subject:'rejoined',occurredAt:new Date(1)})
    assert.equal((await db.account(tokens.newSession)).id,ids.rejoined)
    state.request = randomUUID()
    await db.reserve(tokens.subscriber,state.request,'reply')
    await db.complete(await db.account(tokens.subscriber),state.request)
    const refunded = randomUUID()
    await db.reserve(tokens.subscriber,refunded,'translation')
    await db.refund(await db.account(tokens.subscriber),refunded)
    state.expected = await snapshot()
    assert.deepEqual(state.expected,{accounts:9998,requests:2,total:3})
    console.log('PASS  Committed deletions, revocation, sign-out, reauthorization, usage and refund after backup')
  } else {
    assert.deepEqual(await snapshot(),state.expected)
    const matching = async name=>(await pool.query('SELECT original_id FROM accounts WHERE id=$1',[ids[name]])).rows
    for (const name of ['erased','revoked']) assert.deepEqual(await matching(name),[])
    assert.deepEqual(await matching('rejoined'),[{original_id:null}])
    for (const token of Object.values(tokens)) await assert.rejects(db.account(token),{status:401})
    // Quarantine preserves a pending revocation when WAL is complete.
    // Move the lease forward for the synthetic retry only.
    await assert.rejects(signIn('erased'),{status:503})
    await pool.query('UPDATE pending_revocations SET retry_at=now()')
    const sent = []
    assert.equal((await db.retryRevocations(async grant=>{sent.push(grant)})).completed,1)
    assert.deepEqual(sent,['fake-erased'])
    assert.equal((await query('SELECT count(*)::int AS n FROM pending_revocations')).n,0)
    console.log('PASS  Recovered a sealed revocation after an outage and acknowledged it without restoring the account')
    for (const nonce of [state.nonce,state.pending]) await assert.rejects(db.consume(nonce),{status:401})
    assert.equal((await query('SELECT count(*)::int AS n FROM sessions')).n,0)
    assert.equal((await query('SELECT count(*)::int AS n FROM challenges')).n,0)
    assert.equal((await query('SELECT count(*)::int AS n FROM login_windows')).n,0)
    assert.equal((await query('SELECT count(*)::int AS n FROM accounts WHERE original_id IS NOT NULL')).n,2)
    console.log('PASS  9,998 accounts recovered in order with no old sessions or challenges')

    // Use real sign-in/status routes with simulated Apple responses.
    const probes = []
    const identity = {
      async signIn({code}) { return {subject:code,refreshToken:'new-'+code} },
      async refreshSubscription({originalID,accountID}) {
        probes.push([originalID,accountID])
        if (originalID === 'fake-subscriber') return purchase(originalID)
        return {originalID,expiresAt:new Date(0)}
      }
    }
    const server = api({db,identity,plus,productID:'example.synthetic'})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    try {
      const base = 'http://127.0.0.1:'+server.address().port+'/v1/'
      for (const name of ['rejoined','subscriber','expired']) {
        const {nonce} = await (await fetch(base+'challenge',{method:'POST'})).json()
        const response = await fetch(base+'sign-in',{method:'POST',headers:{'content-type':'application/json'},
          body:JSON.stringify({code:name,nonce})})
        assert.equal(response.status,200)
        const {token,account} = await response.json()
        assert.equal(account.appAccountToken,ids[name])
        assert.equal(account.accountID,(await db.account(token)).incarnation)
        assert.notEqual(account.accountID,account.appAccountToken)
        assert.equal(account.paid,name==='subscriber')
        if (name==='subscriber') {
          assert.equal(account.remaining.reply,99)
          assert.equal(account.remaining.translation,300)
          await assert.rejects(db.reserve(token,state.request,'reply'),{status:409})
          assert.ok(await db.remove(token,async grant=>assert.equal(grant,'new-subscriber')))
        }
      }
      assert.deepEqual(probes,[['fake-subscriber',ids.subscriber],['fake-expired',ids.expired]])
      assert.equal((await snapshot()).total,3)
      console.log('PASS  Fresh grant replaces old grant, only verified subscription resumes and duplicate stays blocked')
    } finally { server.close();server.closeAllConnections() }
  }
  if (phase !== 'verify') await writeFile(file,JSON.stringify(state),{mode:0o600})
} finally { await pool.end() }
