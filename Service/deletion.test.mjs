import assert from 'node:assert/strict'
import {test} from 'node:test'
import {randomBytes,randomUUID} from 'node:crypto'
import {readFile} from 'node:fs/promises'
import {once} from 'node:events'
import pg from 'pg'
import {store} from './store.mjs'
import {api} from './http.mjs'

const socket = process.env.NB_TEST_SOCKET
test('Local deletion and durable Apple revocation',{skip:!socket,timeout:15000},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool = new pg.Pool({host:socket,database:'postgres',max:1,options:'-c search_path=deletion_tests',
    connectionTimeoutMillis:1000,statement_timeout:2000})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA deletion_tests')
  const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
  await pool.query(schema)
  const master = randomBytes(32)
  const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
  const restart = ()=>store(pool,master,{free:{reply:3},global:10,salesEnabled:false})
  const db = restart()
  const signIn = (subject='old',grant='sealed-only')=>db.signIn({subject,refreshToken:grant})
  const pending = async()=> (await pool.query('SELECT * FROM pending_revocations')).rows
  const due = ()=>pool.query("UPDATE pending_revocations SET retry_at=now()-interval '1 second'")
  const outage = async()=>{ throw Object.assign(new Error('synthetic'),{retryable:true}) }
  const offline = {status:503,message:'temporarily_unavailable'}

  await t.test('missing migration blocks startup and failed enqueue rolls back erasure',async()=>{
    await db.bind(binding)
    const token = await signIn()
    await pool.query('DROP TABLE pending_revocations')
    await assert.rejects(db.bind(binding),{code:'42P01'})
    let contacted = false
    await assert.rejects(db.remove(token,async()=>{contacted=true}),{code:'42P01'})
    assert.equal(contacted,false)
    await db.account(token)
    await pool.query(schema)
    await pool.query(schema)
    await db.bind(binding)
  })

  await t.test('overdue but unexpired sessions can erase locally without waiting for Apple',async()=>{
    const token = await signIn(), sibling = await signIn()
    await db.reserve(token,randomUUID(),'reply')
    await pool.query("UPDATE accounts SET verified_at=now()-interval '25 hours'")
    const gate = Promise.withResolvers()
    let checks = 0, grant
    const identity = {
      async refreshIdentity() { checks++;return outage() },
      async revoke(value) { grant=value;await gate.promise;return outage() }
    }
    const server = api({db,identity})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    const remove = token=>fetch('http://127.0.0.1:'+server.address().port+'/v1/account',{
      method:'DELETE',headers:{authorization:'Bearer '+token},signal:AbortSignal.timeout(2500)})
    try {
      assert.equal((await remove(randomBytes(32).toString('base64url'))).status,401)
      const res = await remove(token)
      assert.equal(res.status,200)
      assert.deepEqual(await res.json(),{ok:true})
      assert.equal(checks,0)
      assert.equal(grant,'sealed-only')
      // There is only one connection. Queries must still succeed mid-revocation.
      for (const table of ['accounts','sessions','usage']) {
        assert.equal((await pool.query('SELECT FROM '+table)).rowCount,0)
      }
      assert.equal((await remove(sibling)).status,401)
      const [job] = await pending()
      assert.deepEqual(Object.keys(job).sort(),['attempt','encrypted_refresh','queued_at','retry_at','subject'])
      assert.equal(job.encrypted_refresh.includes(grant),false)
      assert.equal(job.subject.length,32)
      await assert.rejects(signIn('old','new'),offline)
      await db.account(await signIn('unrelated'))
    } finally { gate.resolve(); await server.shutdown() }
    assert.equal(server.drainCounters().apple_revocation_deferred,1)
  })

  await t.test('a restart retries only due work, and two replicas cannot claim the same lease',async()=>{
    const first = restart(), peer = restart()
    await first.bind(binding)
    const sent = []
    const gate = Promise.withResolvers()
    async function revoke(grant) { sent.push(grant); await gate.promise }
    assert.deepEqual(await first.retryRevocations(revoke),{completed:0,deferred:0,expired:0})
    await due()
    assert.deepEqual(await peer.retryRevocations(outage),{completed:0,deferred:1,expired:0})
    const [job] = await pending()
    assert.equal(job.attempt,2)
    assert.ok(job.retry_at.getTime()>Date.now()+100000)
    await due()
    const one = first.retryRevocations(revoke)
    try {
      assert.deepEqual(await peer.retryRevocations(revoke),{completed:0,deferred:0,expired:0})
      assert.deepEqual(sent,['sealed-only'])
      await assert.rejects(signIn('old','replacement'),offline)
    } finally { gate.resolve(); await one }
    assert.deepEqual(await one,{completed:1,deferred:0,expired:0})
    assert.deepEqual(await pending(),[])
    await db.account(await signIn('old','replacement'))
  })

  await t.test('an expired bearer cannot remove another session or queue its grant',async()=>{
    const expired = await signIn('expired')
    await pool.query("UPDATE sessions SET expires=now()-interval '1 minute' WHERE account=$1",[(await db.account(expired)).id])
    const current = await signIn('expired','fresh')
    let called = false
    await assert.rejects(db.remove(expired,async()=>{ called=true }),{status:401})
    assert.equal(called,false)
    assert.deepEqual(await pending(),[])
    await db.account(current)
  })

  await t.test('late acknowledgements cannot clear another deletion for the same subject',async()=>{
    const gate = Promise.withResolvers(), started = Promise.withResolvers()
    const token = await signIn('late','old')
    const first = db.remove(token,async grant=>{ started.resolve(grant); await gate.promise })
    try {
      assert.equal(await started.promise,'old')
      await due() // Simulate an interrupted worker resuming after its lease.
      const sent = []
      assert.equal((await db.retryRevocations(async grant=>{sent.push(grant)})).completed,1)
      const newer = await signIn('late','new')
      assert.equal(await db.remove(newer,outage),false)
      gate.resolve()
      await first
      assert.equal((await pending()).length,1)
      await due()
      assert.equal((await db.retryRevocations(async grant=>{sent.push(grant)})).completed,1)
      assert.deepEqual(sent,['old','new'])
      assert.deepEqual(await pending(),[])
    } finally { gate.resolve(); await first }
  })

  await t.test('expiry drops unrecoverable ciphertext without a late Apple call',async()=>{
    const token = await signIn('retention')
    assert.equal(await db.remove(token,outage),false)
    await pool.query("UPDATE pending_revocations SET queued_at=now()-interval '8 days'")
    await due()
    let calls = 0
    assert.deepEqual(await db.retryRevocations(async()=>{calls++}),{completed:0,deferred:0,expired:1})
    assert.equal(calls,0)
    assert.deepEqual(await pending(),[])
    await db.account(await signIn('retention','new'))
  })
})
