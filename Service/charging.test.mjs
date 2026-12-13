import assert from 'node:assert/strict'
import { test } from 'node:test'
import { randomBytes, randomUUID } from 'node:crypto'
import { once } from 'node:events'
import { setTimeout as pause } from 'node:timers/promises'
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
    const fields = kind!=='translation' ? {history:[{speaker:'them',text:'Hi'}]} : {text:'Hola'}
    return fetch('http://127.0.0.1:'+server.address().port+'/v1/assist',{method:'POST',
      signal:signal ?? AbortSignal.timeout(5000),body:JSON.stringify({kind,primary:'en',language:'en',...fields}),
      headers:{authorization:'Bearer '+token,'idempotency-key':key,'content-type':'application/json'}})
  }
  async function listen(generate, backend=store(pool,master,limits)) {
    const server = api({db:backend,identity:{},generate})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    t.after(()=>{server.close();server.closeAllConnections()})
    return server
  }
  async function idle(server) {
    const until = performance.now()+3000
    while (server.drainCounters().active) {
      assert.ok(performance.now()<until,'expected request accounting to finish')
      await pause(5)
    }
  }
  await t.test('an upgrade preserves prior charges and refunds and requires the migration before startup',async()=>{
    const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
    await db.bind(binding)
    const token = await login('upgrade')
    const user = await db.account(token)
    await pool.query('ALTER TABLE usage DROP COLUMN IF EXISTS pending')
    await pool.query(`INSERT INTO usage(account,request,kind,billable,started)
      SELECT $1,gen_random_uuid(),'reply',v,now()-interval '10 minutes' FROM (VALUES(true),(false)) x(v)`,[user.id])
    try { await assert.rejects(db.bind(binding),{code:'42703'}) }
    finally { await pool.query(schema) }
    await pool.query(schema)
    await db.bind(binding)
    await db.clean()
    const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE account=$1 ORDER BY billable',[user.id])
    assert.deepEqual(rows,[{pending:false,billable:false},{pending:false,billable:true}])
  })
  await t.test('cancellation before delivery refunds the caller, preserving duplicate and global guards',async()=>{
    const token = await login('cancel')
    const key = randomUUID()
    const before = await total()
    const started = Promise.withResolvers()
    const replica = await listen(async (_,signal)=>{
      started.resolve()
      await once(signal,'abort')
      signal.throwIfAborted()
    })
    const cancel = new AbortController()
    const result = send(replica,token,key,'reply',cancel.signal)
    await Promise.race([started.promise,result.then(()=>assert.fail('provider never called'))])
    cancel.abort()
    await assert.rejects(result,{name:'AbortError'})
    await idle(replica)
    assert.equal((await db.status(token)).remaining.reply,2)
    assert.equal((await send(replica,token,key)).status,409)
    assert.equal(await total(),before+1)
  })
  for (const kind of ['reply','translation','guidance']) {
    await t.test('last '+kind+' slot can return after cancellation on a different replica',async()=>{
      const token = await login('pending-'+kind)
      const user = await db.account(token)
      for (let i=1;i<limits.free[kind];i++) {
        const request = randomUUID()
        await db.reserve(token,request,kind)
        await db.complete(user,request)
      }
      const before = await total()
      const started = Promise.withResolvers()
      const slow = await listen(async (_,signal)=>{
        started.resolve()
        await once(signal,'abort')
        signal.throwIfAborted()
      })
      let calls = 0
      const fast = await listen(async()=>{
        calls++
        if (kind==='translation') return new Response('data: {"choices":[{"delta":{"content":"Hello"},"finish_reason":"stop"}]}\n\n')
        const content = JSON.stringify({read:'Declined',next_move:'Wait',replies:[]})
        return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
      })
      const controller = new AbortController()
      const first = send(slow,token,randomUUID(),kind,controller.signal)
      const retry = randomUUID()
      try {
        await Promise.race([started.promise,first.then(()=>assert.fail('provider never called'))])
        const blocked = await send(fast,token,retry,kind)
        assert.equal(blocked.status,429)
        assert.deepEqual(await blocked.json(),{error:'allowance_pending'})
        assert.equal(calls,0)
        const status = await db.status(token)
        assert.equal(status.remaining[kind],0)
        assert.deepEqual(status.held,{reply:0,translation:0,guidance:0,[kind]:1})
        assert.equal(await total(),before+1)
      } finally {
        controller.abort()
        await assert.rejects(first,{name:'AbortError'})
        await idle(slow)
      }
      const after = await db.status(token)
      assert.equal(after.remaining[kind],1)
      assert.equal(after.held[kind],0)
      const result = await send(fast,token,retry,kind)
      assert.equal(result.status,200)
      await result.text()
      await idle(fast)
      const final = await send(slow,token,randomUUID(),kind)
      assert.equal(final.status,429)
      assert.deepEqual(await final.json(),{error:'daily_limit',reset:after.reset.toISOString()})
      assert.equal((await db.status(token)).held[kind],0)
      assert.equal(calls,1)
      assert.equal(await total(),before+2)
    })
  }
  for (const kind of ['reply','translation']) {
    await t.test('invisible '+kind+' output leaves the user allowance available',async()=>{
      const token = await login('empty-'+kind)
      const key = randomUUID()
      const before = await total()
      const replica = await listen(async()=>{
        if (kind === 'translation') {
          return new Response('data: {"choices":[{"delta":{"content":"\\u200d\\u2060"},"finish_reason":"stop"}]}\n\n')
        }
        const content = JSON.stringify({read:'\u200d\u2060',next_move:'Wait',replies:[]})
        return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
      })
      const response = await send(replica,token,key,kind)
      await response.text()
      await idle(replica)
      const after = await db.status(token)
      assert.deepEqual({status:response.status,remaining:after.remaining[kind]}, {status:502,remaining:2})
      assert.equal((await send(replica,token,key,kind)).status,409)
      const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
      assert.deepEqual(rows,[{pending:false,billable:false}])
      assert.equal(await total(),before+1)
    })
  }
  await t.test('a practice speaker reversal returns the reply allowance but still counts provider work',async()=>{
    const token = await login('practice-perspective')
    const before = await total()
    let output
    const replica = await listen(async()=>{
      const content = JSON.stringify({text1:output, meaning1:'fictional meaning'})
      return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
    })
    async function exercise(practice,draft,answer,expected) {
      output = answer
      const request = randomUUID()
      const response = await fetch('http://127.0.0.1:'+replica.address().port+'/v1/assist',{
        method:'POST',signal:AbortSignal.timeout(5000),
        headers:{authorization:'Bearer '+token,'idempotency-key':request,'content-type':'application/json'},
        body:JSON.stringify({kind:'reply',practice,scene:'an old friend',primary:'en',language:'en',
          history:[{speaker:'them',text:'free later?'}],draft})
      })
      const body = await response.text()
      await idle(replica)
      assert.equal(response.status,expected)
      assert.equal(body.includes(answer),expected===200)
      const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[request])
      assert.deepEqual(rows,[{pending:false,billable:expected===200}])
    }
    await exercise('translate','I can stay a little','fik dal chwe',502)
    await exercise('polish','can you stay?','fiyye dal?',502)
    assert.equal((await db.status(token)).remaining.reply,2)
    await exercise('translate','I can stay a little','fiyye dal chwe',200)
    assert.equal((await db.status(token)).remaining.reply,1)
    assert.equal(await total(),before+3)
  })
  await t.test('damaged draft input is rejected before inference or reservation',async()=>{
    const token = await login('damaged-input')
    const before = await total()
    let calls = 0
    const replica = await listen(async()=>{calls++; throw Error()})
    const body = Buffer.from(JSON.stringify({kind:'translation',primary:'en',language:'es',text:'Meet at 8'}))
    body[body.indexOf('8')] = 0xff
    const response = await fetch('http://127.0.0.1:'+replica.address().port+'/v1/assist',{
      method:'POST',body,signal:AbortSignal.timeout(5000),
      headers:{authorization:'Bearer '+token,'idempotency-key':randomUUID(),'content-type':'application/json'}
    })
    await idle(replica)
    assert.equal(response.status,400)
    assert.deepEqual(await response.json(),{error:'invalid_json'})
    assert.equal(calls,0)
    assert.equal(await total(),before)
  })
  for (const kind of ['reply','guidance']) {
    await t.test(kind+' returns the allowance after a damaged or oversized provider answer',async()=>{
      const token = await login('damaged-output-'+kind)
      const before = await total()
      let calls = 0
      const replica = await listen(async()=>{
        const read = kind==='reply' ? 'Wait until 8' : '👋'.repeat(16384)
        const content = JSON.stringify({read,next_move:'Wait',replies:[]})
        if (++calls===1) {
          const bytes = Buffer.from(JSON.stringify({choices:[{message:{content},finish_reason:'stop'}]}))
          if (kind==='reply') bytes[bytes.indexOf('8')] = 0xff
          return new Response(bytes)
        }
        const ok = JSON.stringify({read:'Wait until 8',next_move:'Wait',replies:[]})
        return Response.json({choices:[{message:{content:ok},finish_reason:'stop'}]})
      })
      const key = randomUUID()
      const failed = await send(replica,token,key,kind)
      await idle(replica)
      assert.equal(failed.status,502)
      assert.deepEqual(await failed.json(),{error:'incomplete'})
      assert.equal((await db.status(token)).remaining[kind],limits.free[kind])
      const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
      assert.deepEqual(rows,[{pending:false,billable:false}])
      const retry = await send(replica,token,randomUUID(),kind)
      assert.equal(retry.status,200)
      assert.match(await retry.text(),/Wait until 8/)
      await idle(replica)
      assert.equal((await db.status(token)).remaining[kind],limits.free[kind]-1)
      assert.equal(await total(),before+2)
    })
  }
  for (const disconnect of [false,true]) {
    await t.test(disconnect ? 'closing after visible output cannot bypass the allowance' :
      'a provider interruption after partial output returns the allowance',async()=>{
      const token = await login('stream-'+disconnect)
      const key = randomUUID()
      const before = await total()
      let stream
      const replica = await listen(async (_,signal)=>new Response(new ReadableStream({start(controller){
        stream = controller
        controller.enqueue(Buffer.from('data: {"choices":[{"delta":{"content":"partial"}}]}\n\n'))
        signal.addEventListener('abort',()=>controller.error(signal.reason),{once:true})
      }})))
      const cancel = new AbortController()
      const response = await send(replica,token,key,'translation',cancel.signal)
      const reader = response.body.getReader()
      assert.match(new TextDecoder().decode((await reader.read()).value),/partial/)
      if (disconnect) cancel.abort()
      else stream.error(new Error('interrupted'))
      await assert.rejects(reader.read())
      await replica.shutdown()
      const stats = replica.drainCounters()
      assert.equal(stats.translation_interrupted,disconnect?undefined:1)
      assert.equal(stats.assist_incomplete,disconnect?undefined:1)
      assert.equal(stats.http_200,undefined)
      assert.equal(replica.drainCounters().translation_interrupted,undefined)
      assert.equal((await db.status(token)).remaining.translation,disconnect?1:2)
      const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
      assert.deepEqual(rows,[{pending:false,billable:disconnect}])
      assert.equal(await total(),before+1)
    })
  }
  for (const settlement of ['complete','refund']) {
    await t.test('shutdown waits for '+settlement+' after the client disconnects',{timeout:5000},async()=>{
      const token = await login('shutdown-'+settlement)
      const key = randomUUID()
      const started = Promise.withResolvers(), release = Promise.withResolvers()
      const settling = Promise.withResolvers()
      const replica = await listen(async (_,signal)=>{
        started.resolve()
        if (settlement==='refund') {
          await once(signal,'abort')
          signal.throwIfAborted()
        }
        const content = JSON.stringify({read:'Declined',next_move:'Wait',replies:[]})
        return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
      },{...db,[settlement]:async (...args)=>{
        settling.resolve()
        await release.promise
        await db[settlement](...args)
      }})
      const controller = new AbortController()
      const result = send(replica,token,key,'reply',controller.signal)
      await started.promise
      if (settlement==='refund') {
        controller.abort()
        await assert.rejects(result,{name:'AbortError'})
      } else {
        const response = await result
        assert.equal(response.status,200)
        await response.text()
      }
      await settling.promise
      let stopped = false
      const closed = once(replica,'close')
      const stopping = replica.shutdown()
      assert.equal(replica.shutdown(),stopping)
      const drain = stopping.then(()=>{ stopped = true })
      await closed
      await pause(0)
      const early = stopped
      release.resolve()
      await drain
      assert.equal(early,false,'the pool could close before '+settlement)
      assert.equal(replica.drainCounters().active,0)
      const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
      assert.deepEqual(rows,[{pending:false,billable:settlement==='complete'}])
    })
  }
  for (const settlement of ['complete','refund']) {
    for (const [mode,description] of Object.entries({
      before:'a disconnect before the write', after:'lost acknowledgment after commit',
      conflict:'a transaction conflict', driver:'a closed driver connection',
      persistent:'a persistent outage', permanent:'a permissions error'
    })) {
      await t.test(settlement+' handles '+description+' without repeating inference',{timeout:5000},async()=>{
        const token = await login(settlement+'-'+mode)
        const key = randomUUID()
        const before = await total()
        let calls = 0, writes = 0
        const faulty = store({query:async (...args)=>{
          writes++
          if (mode==='permanent') throw Object.assign(new Error('private database detail'),{code:'42501'})
          if (writes===1 || mode==='persistent') {
            if (mode==='after') await pool.query(...args)
            if (mode==='conflict') return pool.query("DO $$ BEGIN RAISE SQLSTATE '40001'; END $$")
            if (mode==='driver') throw new Error('Connection terminated unexpectedly')
            throw Object.assign(new Error('private database detail'),{code:'ECONNRESET'})
          }
          return pool.query(...args)
        }},master,limits)
        const replica = await listen(async ()=>{
          calls++
          if (settlement==='refund') throw new Error('fictional provider failure')
          const content = JSON.stringify({read:'Declined',next_move:'Wait',replies:[]})
          return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
        },{...db,[settlement]:faulty[settlement]})
        const response = await send(replica,token,key)
        assert.equal(response.status,settlement==='complete'?200:503)
        assert.doesNotMatch(await response.text(),/private database detail/)
        await replica.shutdown()
        const pending = mode==='persistent' || mode==='permanent'
        const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
        assert.deepEqual(rows,[{pending,billable:pending || settlement==='complete'}])
        assert.equal(writes,mode==='permanent'?1:2)
        assert.equal(calls,1)
        assert.equal(await total(),before+1)
        assert.equal((await db.status(token)).remaining.reply,!pending && settlement==='refund'?2:1)
        const stats = replica.drainCounters()
        assert.equal(stats.assist_settlement_failed,pending?1:undefined)
        assert.equal(stats.assist_settlement_retried,pending?undefined:1)
        assert.equal(stats.active,0)
        assert.doesNotMatch(JSON.stringify(stats),/private database detail/)
      })
    }
  }
  await t.test('a crashed worker’s abandoned request stops consuming quota without allowing a replay',async()=>{
    const token = await login('crash')
    const user = await db.account(token)
    const key = randomUUID()
    const before = await total()
    await db.reserve(token,key,'reply')
    assert.equal((await db.status(token)).remaining.reply,1)
    await pool.query("UPDATE usage SET started=started-interval '3 minutes' WHERE request=$1",[key])
    assert.equal((await db.status(token)).remaining.reply,2)
    await db.clean()
    await db.complete(user,key)
    const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
    assert.deepEqual(rows,[{pending:false,billable:false}])
    await assert.rejects(db.reserve(token,key,'reply'),{status:409})
    assert.equal(await total(),before+1)
  })
  await t.test('a terminal result cannot be changed by a late or duplicate settlement',async()=>{
    const token = await login('settle')
    const user = await db.account(token)
    const success = randomUUID(), failure = randomUUID()
    await db.reserve(token,success,'reply')
    await db.reserve(token,failure,'reply')
    await pool.query(schema)
    await db.complete(user,success)
    await db.refund(user,failure)
    await db.refund(user,success)
    await db.complete(user,failure)
    const {rows} = await pool.query('SELECT request,billable,pending FROM usage WHERE account=$1 ORDER BY billable',[user.id])
    assert.deepEqual(rows,[{request:failure,billable:false,pending:false},{request:success,billable:true,pending:false}])
    assert.equal((await db.status(token)).remaining.reply,1)
  })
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
    await Promise.all(replicas.map(idle))
    const {rows} = await pool.query('SELECT pending,billable FROM usage WHERE request=$1',[key])
    assert.deepEqual(rows,[{pending:false,billable:true}])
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
