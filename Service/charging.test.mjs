import assert from 'node:assert/strict'
import { test } from 'node:test'
import { randomBytes, randomUUID } from 'node:crypto'
import { once } from 'node:events'
import { readFile } from 'node:fs/promises'
import pg from 'pg'
import { api } from './http.mjs'
import { store } from './store.mjs'

const socket = process.env.NB_TEST_SOCKET

test('Allowance accounting across service replicas and UTC rollover',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool = new pg.Pool({host:socket,database:'postgres',max:8,
    options:'-c search_path=charging_tests,pg_catalog -c timezone=America/Los_Angeles'})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA charging_tests')
  const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
  await pool.query(schema)
  const master = randomBytes(32)
  const limits = {free:{reply:2,guidance:1,translation:2},global:100,salesEnabled:false}
  const db = store(pool,master,limits)
  const login = subject=>db.signIn({subject,refreshToken:'fictional'})
  const total = async()=> (await pool.query('SELECT coalesce(sum(requests),0)::int AS n FROM daily_budget')).rows[0].n
  const send = async (server,token,key,kind='reply',signal)=>{
    const fields = kind==='reply' ? {history:[{speaker:'them',text:'Hi'}]} : {text:'Hola'}
    return fetch('http://127.0.0.1:'+server.address().port+'/v1/assist',{method:'POST',
      signal:signal ?? AbortSignal.timeout(5000),body:JSON.stringify({kind,primary:'en',language:'en',...fields}),
      headers:{authorization:'Bearer '+token,'idempotency-key':key,'content-type':'application/json'}})
  }
  async function listen(generate) {
    const server = api({db:store(pool,master,limits),identity:{},generate})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    t.after(()=>{server.close();server.closeAllConnections()})
    return server
  }
  await t.test('simultaneous duplicate deliveries across two sessions and replicas spend only once',async()=>{
    const tokens = [await login('duplicate'),await login('duplicate')]
    const key = randomUUID()
    const before = await total()
    let calls = 0
    const generate = async()=>{
      calls++
      const content = JSON.stringify({read:'Declined',next_move:'Wait',replies:[]})
      return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
    }
    const replicas = [await listen(generate),await listen(generate)]
    const results = await Promise.all(Array.from({length:16},(_,i)=>
      send(replicas[i%2],tokens[i%2],i%2 ? key.toUpperCase() : key)))
    assert.equal(results.filter(r=>r.status===200).length,1)
    assert.equal(results.filter(r=>r.status===409).length,15)
    assert.equal(calls,1)
    assert.equal(await total(),before+1)
    assert.equal((await db.status(tokens[0])).remaining.reply,1)
  })
  await t.test('a retried failure stays free and duplicate even at the burst ceiling',async()=>{
    const token = await login('duplicate-failure')
    const user = await db.account(token)
    const key = randomUUID()
    const before = await total()
    const replica = await listen(async()=>{throw new Error('fictional outage')})
    assert.equal((await send(replica,token,key)).status,503)
    await pool.query(`INSERT INTO usage(account,request,kind,billable)
      SELECT $1,gen_random_uuid(),'reply',false FROM generate_series(1,23)`,[user.id])
    assert.equal((await send(replica,token,key)).status,409)
    assert.equal((await send(replica,token,randomUUID())).status,429)
    assert.equal((await db.status(token)).remaining.reply,2)
    assert.equal(await total(),before+1)
  })
  await t.test('UTC rollover resets allowances and global budget, preserving the rolling burst',async()=>{
    const token = await login('midnight')
    const user = await db.account(token)
    // Set only this fixture's statement clock. No system time changes.
    await pool.query(`CREATE FUNCTION charging_tests.statement_timestamp() RETURNS timestamptz LANGUAGE sql STABLE
      AS $$ SELECT timestamptz '2036-01-02T00:00:10Z' $$`)
    try {
      await pool.query(`INSERT INTO usage(account,request,kind,started)
        SELECT $1,gen_random_uuid(),'reply','2036-01-01T23:59:50Z' FROM generate_series(1,23)`,[user.id])
      await pool.query("INSERT INTO daily_budget VALUES ('2036-01-01',100)")
      const info = await db.status(token)
      assert.equal(info.remaining.reply,2)
      assert.equal(info.reset.toISOString(),'2036-01-03T00:00:00.000Z')
      assert.equal(info.burst,23)
      const key = randomUUID()
      assert.equal((await db.reserve(token,key,'reply')).remaining.reply,1)
      const usage = await pool.query('SELECT started FROM usage WHERE account=$1 AND request=$2',[user.id,key])
      assert.equal(usage.rows[0].started.toISOString(),'2036-01-02T00:00:10.000Z')
      assert.equal((await pool.query("SELECT requests FROM daily_budget WHERE day='2036-01-02'")).rows[0].requests,1)
      await assert.rejects(db.reserve(token,randomUUID(),'reply'),{status:429,message:'slow_down'})
      assert.equal((await db.status(token)).remaining.reply,1)
    } finally { await pool.query('DROP FUNCTION charging_tests.statement_timestamp()') }
  })
})
