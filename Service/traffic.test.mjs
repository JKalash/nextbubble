import assert from 'node:assert/strict'
import { test } from 'node:test'
import { randomBytes, randomUUID } from 'node:crypto'
import { once } from 'node:events'
import { readFile } from 'node:fs/promises'
import { setTimeout as pause } from 'node:timers/promises'
import pg from 'pg'
import { api } from './http.mjs'
import { store } from './store.mjs'

const socket = process.env.NB_TEST_SOCKET
const free = {reply:10, guidance:2, translation:40}
const question = '¿Te va bien mañana?'
const message = {kind:'reply',primary:'en',language:'es',history:[{speaker:'them',text:question}]}
const gloss = {kind:'translation',primary:'en',language:'en',text:question}

function synthetic(body) {
  if (body.stream) {
    return new Response('data: {"choices":[{"delta":{"content":"Does tomorrow work?"},"finish_reason":"stop"}]}\n\n')
  }
  const replies = [['¿A qué hora?', 'What time?'],['Quizás', 'Maybe'],['Otro día', 'Another day']]
    .map(([reply,meaning])=>({style:'Option',reply,meaning}))
  const content = JSON.stringify({read:'An invitation',next_move:'Check the time',replies})
  return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
}

async function setup(t, schema, {generate,identity={},concurrency=12,global=100,connections=4}) {
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool = new pg.Pool({host:socket,database:'postgres',max:connections,
    options:'-c search_path='+schema,connectionTimeoutMillis:3000,statement_timeout:5000})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA '+schema)
  await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
  const db = store(pool,randomBytes(32),{free,global,salesEnabled:false})
  const server = api({db,identity,generate,concurrency})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>{server.close();server.closeAllConnections()})
  const base = 'http://127.0.0.1:'+server.address().port
  async function send(path,token,body,method='POST',key=randomUUID()) {
    const response = await fetch(base+path,{method,signal:AbortSignal.timeout(10000),
      headers:{authorization:'Bearer '+token,'idempotency-key':key,'content-type':'application/json'},
      body:JSON.stringify(body)})
    return {status:response.status,text:await response.text()}
  }
  const assist = (token,body,key)=>send('/v1/assist',token,body,'POST',key)
  const login = subject=>db.signIn({subject,refreshToken:'fictional'})
  return {pool,db,server,assist,send,login}
}

test('Six simultaneous bilingual copies leave room to end sessions before AI delivery',
  {skip:!socket,timeout:15000},async t=>{
    const busy = Promise.withResolvers(), resume = Promise.withResolvers()
    const removing = Promise.withResolvers(), finishDelete = Promise.withResolvers()
    let started = 0
    const {db,pool,server,login,send,assist} = await setup(t,'traffic_tests',{
      generate:async body=>{
        if (++started===12) busy.resolve()
        await resume.promise
        return synthetic(body)
      },
      identity:{
        revoke:async()=>{removing.resolve();await finishDelete.promise},
        verifyNotification:async()=>({subject:'person-2',occurredAt:new Date(Date.now()+1000)})
      }
    })
    const people = await Promise.all(Array.from({length:7},(_,i)=>login('person-'+i)))
    const pending = Promise.all(people.slice(0,6).flatMap(token=>[assist(token,gloss),assist(token,message)]))
    const early = result=>{throw new Error('Expected work to remain pending, got '+result.status)}
    let deleting
    try {
      await Promise.race([busy.promise,pending.then(results=>early(results[0]))])
      assert.equal(server.drainCounters().active,12)
      const rejected = await assist(people[6],message)
      assert.equal(rejected.status,503)
      assert.deepEqual(JSON.parse(rejected.text),{error:'capacity'})
      assert.deepEqual((await db.status(people[6])).remaining,free)
      const logout = await send('/v1/logout',people[0])
      assert.equal(logout.status,200,'Sign out while all AI requests are waiting')
      deleting = send('/v1/account',people[1],undefined,'DELETE')
      await Promise.race([removing.promise,deleting.then(early)])
      const event = await send('/v1/apple-events',undefined,{payload:'synthetic'})
      assert.equal(event.status,200)
      assert.equal((await send('/v1/account',people[6],undefined,'DELETE')).status,503)
      assert.equal((await send('/ready',undefined,undefined,'GET')).status,200)
      assert.equal((await send('/ready',people[6])).status,503)
      assert.equal((await send('/v1/account',people[6],undefined,'GET')).status,503)
      finishDelete.resolve()
      assert.equal((await deleting).status,200)
      for (const token of people.slice(0,3)) await assert.rejects(db.account(token),{status:401})
      assert.equal(started,12)
    } finally {
      finishDelete.resolve()
      await deleting
      resume.resolve()
      await pending
    }
    const responses = await pending
    for (const {status,text} of responses.slice(0,6)) {
      assert.equal(status,401)
      assert.deepEqual(JSON.parse(text),{error:'sign_in'})
    }
    for (const {status,text} of responses.slice(6)) {
      assert.equal(status,200)
      assert.match(text,/Does tomorrow work|A qué hora/)
    }
    // Response delivery precedes the final database settlement.
    for (let i=0;i<200 && (await pool.query('SELECT FROM usage WHERE pending')).rowCount;i++) await pause(5)
    const {rows:[usage]} = await pool.query('SELECT count(*)::int AS total, count(*) FILTER(WHERE billable)::int AS charged, count(*) FILTER(WHERE pending)::int AS pending FROM usage')
    // Account deletion and Apple revocation cascade their records. Logout refunds both requests.
    assert.deepEqual(usage,{total:8,charged:6,pending:0})
    assert.equal((await pool.query('SELECT sum(requests)::int AS count FROM daily_budget')).rows[0].count,12)
    const stats = server.drainCounters()
    assert.equal(stats.active,0)
    assert.equal(stats.peak_active,14)
    assert.equal(stats.capacity_rejected,4)
    assert.equal(server.drainCounters().peak_active,0)
    assert.equal((await assist(people[6],message)).status,200)
  })

test('Overlapping readiness probes share a check and a failure never sticks',async t=>{
  const check = Promise.withResolvers(), arrived = Promise.withResolvers()
  let calls = 0, requests = 0
  const db = {ready:async()=>{ if (++calls===1) await check.promise }}
  const server = api({db,concurrency:1})
  server.on('request',()=>{ if (++requests===4) arrived.resolve() })
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>{server.close();server.closeAllConnections()})
  const probe = async()=>{
    const r = await fetch('http://127.0.0.1:'+server.address().port+'/ready',{signal:AbortSignal.timeout(3000)})
    await r.text()
    return r.status
  }
  const pending = Promise.all(Array.from({length:4},probe))
  await Promise.race([arrived.promise,pending])
  check.reject(new Error('synthetic outage'))
  assert.deepEqual(await pending,[503,503,503,503])
  assert.equal(calls,1)
  assert.equal(await probe(),200)
  assert.equal(calls,2)
  assert.equal(server.drainCounters().peak_active,0)
})
