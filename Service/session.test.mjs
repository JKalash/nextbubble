import assert from 'node:assert/strict'
import { test } from 'node:test'
import { once } from 'node:events'
import { api } from './http.mjs'
import { randomBytes,randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { setTimeout as pause } from 'node:timers/promises'
import pg from 'pg'
import { store } from './store.mjs'

const socket = process.env.NB_TEST_SOCKET
const unauthorized = {status:401, message:'sign_in'}

test('Session invalidation with real PostgreSQL and a delayed synthetic identity service',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool = new pg.Pool({host:socket,database:'postgres',max:4,options:'-c search_path=session_tests',
    connectionTimeoutMillis:1500,statement_timeout:2000})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA session_tests')
  const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
  await pool.query(schema)
  const master = randomBytes(32)
  const limits = {free:{reply:10,translation:10},global:100,salesEnabled:false}
  const db = store(pool,master,limits)
  const login = (subject,grant='old')=>db.signIn({subject,refreshToken:grant})
  const budget = async()=> (await pool.query('SELECT sum(requests)::int AS count FROM daily_budget')).rows[0].count

  // Wait for PostgreSQL to confirm the query is blocked, rather than assuming
  // a fixed delay is enough to place logout between lookup and row lock.
  async function whileQueued(lock,values,action,invalidate,expected=401) {
    const blocker = await pool.connect()
    let pending
    try {
      await blocker.query('BEGIN')
      await blocker.query(lock,values)
      pending = Promise.allSettled([action()])
      const until = performance.now()+1500
      while (true) {
        const {rowCount} = await pool.query(
          'SELECT 1 FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid))',[blocker.processID])
        if (rowCount) break
        assert.ok(performance.now()<until,'expected a blocked row lock')
        await pause(5)
      }
      await invalidate()
    } finally {
      await blocker.query('ROLLBACK')
      blocker.release()
      await pending
    }
    const [result] = await pending
    assert.equal(result.status,'rejected')
    assert.equal(result.reason.status ?? result.reason.name,expected)
  }

  await t.test('sign-out cancels a reservation queued behind an account lock',async()=>{
    const token = await login('queued')
    const {id} = await db.account(token)
    const total = await budget()
    await whileQueued('SELECT id FROM accounts WHERE id=$1 FOR UPDATE',[id],
      ()=>db.reserve(token,randomUUID(),'reply'),()=>db.logout(token))
    assert.equal(await budget(),total)
    assert.equal((await pool.query('SELECT 1 FROM usage WHERE account=$1',[id])).rowCount,0)
  })
  await t.test('sign-out during a budget lock rolls back both usage counters',async()=>{
    const token = await login('busy-budget')
    const {id} = await db.account(token)
    await db.reserve(token,randomUUID(),'reply')
    const total = await budget()
    await whileQueued('SELECT day FROM daily_budget FOR UPDATE',[],
      ()=>db.reserve(token,randomUUID(),'reply'),()=>db.logout(token))
    assert.equal(await budget(),total)
    assert.equal((await pool.query('SELECT 1 FROM usage WHERE account=$1',[id])).rowCount,1)
  })
  await t.test('disconnect during a pending reservation spends no allowance',async()=>{
    const token = await login('cancelled')
    const controller = new AbortController()
    const total = await budget()
    await whileQueued('SELECT day FROM daily_budget FOR UPDATE',[],
      ()=>db.reserve(token,randomUUID(),'reply',controller.signal),()=>controller.abort(),'AbortError')
    assert.equal(await budget(),total)
    assert.equal((await db.status(token)).remaining.reply,10)
  })
  await t.test('a signed-out token cannot complete a queued account deletion',async()=>{
    const token = await login('delete')
    const sibling = await login('delete')
    const {id} = await db.account(token)
    let revoked = false
    await whileQueued('SELECT id FROM accounts WHERE id=$1 FOR UPDATE',[id],
      ()=>db.remove(token,async()=>{ revoked = true }),()=>db.logout(token))
    assert.equal(revoked,false)
    assert.equal((await db.account(sibling)).id,id)
  })

  await t.test('a delayed Apple revocation only retains sessions issued after reauthorization',async()=>{
    const subject = 'reauthorized'
    const legacy = await login(subject)
    const {id} = await db.account(legacy)
    await pool.query('ALTER TABLE sessions DROP COLUMN issued_at') // Simulate the legacy schema.
    await pool.query(schema)
    await pool.query(schema)
    const old = await login(subject)
    await pool.query(`UPDATE sessions SET issued_at=now()-interval '2 hours'
      WHERE account=$1 AND issued_at IS NOT NULL`,[id])
    const current = await login(subject,'new')
    const event = {subject,occurredAt:new Date(Date.now()-3600000)}
    await db.revoked(event)
    await db.revoked(event)
    await assert.rejects(db.account(old),unauthorized)
    await assert.rejects(db.account(legacy),unauthorized)
    assert.equal((await db.account(current)).id,id)
    assert.ok(await db.remove(current,async grant=>assert.equal(grant,'new')))
  })

  async function duringCheck(subject,action,{count=1,rejected=false}={}) {
    const token = await login(subject)
    const {id,incarnation} = await db.account(token)
    await pool.query("UPDATE accounts SET verified_at=now()-interval '25 hours' WHERE id=$1",[id])
    let notify, resume
    const started = new Promise(resolve=>{notify=resolve})
    const release = new Promise(resolve=>{resume=resolve})
    let checks = 0
    const refresh = async grant=>{
      checks++
      notify(grant)
      await release
      if (rejected) return null
      return subject
    }
    // Hold the check until every caller has read the due account. A caller that
    // reads it but arrives after the check ends would rightly start another.
    const query = pool.query
    let reads = 0, joined
    const all = new Promise(resolve=>{joined=resolve})
    pool.query = async(...input)=>{
      const result = await query.apply(pool,input)
      if (String(input[0]).includes(' AS due') && ++reads===count) setImmediate(joined)
      return result
    }
    const results = Promise.allSettled(Array.from({length:count},()=>db.account(token,refresh)))
    try {
      assert.equal(await started,'old')
      await all.finally(()=>{ pool.query = query })
      await action(token,incarnation)
    } finally {
      resume()
      await results
    }
    assert.equal(checks,1)
    return results
  }

  await t.test('sign-out wins over a successful delayed identity check',async()=>{
    const [result] = await duringCheck('logout-refresh',token=>db.logout(token))
    assert.equal(result.reason?.status,401)
  })
  await t.test('parallel checks share work and leave the connection pool available',async()=>{
    const results = await duringCheck('busy',async()=>{
      await db.account(await login('unrelated'))
    },{count:16})
    assert.ok(results.every(result=>result.status==='fulfilled'))
  })
  await t.test('a late grant rejection cannot invalidate a newer grant',async()=>{
    let fresh
    await duringCheck('renew',async()=>{fresh = await login('renew','new')},{rejected:true})
    await db.account(fresh)
    assert.ok(await db.remove(fresh,async grant=>assert.equal(grant,'new')))
  })
  await t.test('deletion and recreation invalidate a delayed check without harming the replacement',async()=>{
    let replacement
    const [result] = await duringCheck('recreate',async(token,previous)=>{
      assert.ok(await db.remove(token,async grant=>assert.equal(grant,'old')))
      replacement = await login('recreate','new')
      assert.notEqual((await db.account(replacement)).incarnation,previous)
    })
    assert.equal(result.reason?.status,401)
    await db.account(replacement)
  })
  await t.test('a late rejection from one replica cannot undo another replica’s successful check',async()=>{
    const peer = store(pool,master,limits)
    const [result] = await duringCheck('replica',async token=>{
      await peer.account(token,async()=> 'replica')
    },{rejected:true})
    assert.equal(result.status,'fulfilled')
  })
  await t.test('explicit rejection invalidates the unchanged grant and all its sessions',async()=>{
    const sibling = await login('expired')
    const results = await duringCheck('expired',async()=>{},{count:4,rejected:true})
    assert.ok(results.every(result=>result.reason?.status===401))
    await assert.rejects(db.account(sibling),unauthorized)
  })

  for (const kind of ['reply','translation']) {
    await t.test('logout before the first '+kind+' bytes withholds the result',async()=>{
      const token = await login('cancel-'+kind)
      let notify
      const started = new Promise(resolve=>{notify=resolve})
      const generate = async()=>new Response(new ReadableStream({start:notify}))
      const server = api({db,identity:{},generate})
      server.listen(0,'127.0.0.1')
      await once(server,'listening')
      try {
        const input = kind==='reply' ? {history:[{speaker:'them',text:'Hi'}]} : {text:'Hola'}
        const pending = fetch('http://127.0.0.1:'+server.address().port+'/v1/assist',{
          method:'POST',signal:AbortSignal.timeout(5000),
          headers:{authorization:'Bearer '+token,'idempotency-key':randomUUID(),'content-type':'application/json'},
          body:JSON.stringify({kind,primary:'en',language:'en',...input})
        })
        const stream = await Promise.race([started,pending.then(()=>assert.fail('provider never called'))])
        await db.logout(token)
        const content = JSON.stringify({read:'private',next_move:'wait',replies:[]})
        const body = kind==='reply' ? JSON.stringify({choices:[{finish_reason:'stop',message:{content}}]}) :
          'data: {"choices":[{"delta":{"content":"private"},"finish_reason":"stop"}]}\n\n'
        stream.enqueue(new TextEncoder().encode(body))
        stream.close()
        const response = await pending
        assert.equal(response.status,401)
        assert.deepEqual(await response.json(),{error:'sign_in'})
        assert.equal(response.headers.has('x-replies-left'),false)
      } finally { server.close();server.closeAllConnections() }
    })
  }
})
