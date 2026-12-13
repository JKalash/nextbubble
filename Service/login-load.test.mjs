import assert from 'node:assert/strict'
import {randomBytes} from 'node:crypto'
import {once} from 'node:events'
import {readFile} from 'node:fs/promises'
import {test} from 'node:test'
import pg from 'pg'
import {api} from './http.mjs'
import {store} from './store.mjs'

// Separate from the reply benchmark. Make every login cross two independent
// application instances on the same writer. Only Apple is simulated.
if (process.env.LOGIN_BENCH==='1') test('10,000 HTTP sign-ins during replica overlap',{timeout:240000},async t=>{
  const socket = process.env.NB_TEST_SOCKET
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const master = randomBytes(32)
  const free = {reply:10,guidance:2,translation:40}
  const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
  const pools = [], servers = []
  t.after(async()=>{
    await Promise.all(servers.map(server=>server.shutdown()))
    await Promise.all(pools.map(pool=>pool.end()))
  })
  let exchanges = 0, checks = 0, outage = false
  const identity = {
    async signIn({code}) {
      exchanges++
      return {subject:code,refreshToken:'fictional:'+code}
    },
    async refreshIdentity(grant) {
      checks++
      if (outage) throw Error('interrupted synthetic response')
      return grant.slice('fictional:'.length)
    }
  }
  async function replica() {
    const pool = new pg.Pool({host:socket,database:'postgres',max:4,options:'-c search_path=login_load',
      connectionTimeoutMillis:3000,statement_timeout:5000})
    pools.push(pool)
    if (pools.length===1) {
      await pool.query('CREATE SCHEMA login_load')
      await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
    }
    const db = store(pool,master,{free,global:100,salesEnabled:false})
    await db.bind(binding)
    const server = api({db,identity,privateALB:true,concurrency:12})
    servers.push(server)
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    const url = 'http://127.0.0.1:'+server.address().port+'/v1/'
    return async (ip,path,body,token,expected=200)=>{
      const response = await fetch(url+path,{method:token?'GET':'POST',
        headers:{'content-type':'application/json','x-forwarded-for':ip,
          ...(token?{authorization:'Bearer '+token}:{})},
        body:body && JSON.stringify(body)})
      const result = await response.json()
      assert.equal(response.status,expected,path+' '+response.status)
      return result
    }
  }
  const peers = [await replica(),await replica()]
  const n = 10000, parallel = 12, sources = 100
  const profiles = new Set(), elapsed = [], sessions = []
  const start = performance.now()
  let cursor = 0
  const workers = Array.from({length:parallel},async()=>{
    while (cursor<n) {
      const i = cursor++
      const ip = '198.51.100.'+(i%sources+1)
      const [issue,exchange] = i%2 ? peers : [peers[1],peers[0]]
      const begin = performance.now()
      const {nonce} = await issue(ip,'challenge')
      assert.equal(nonce?.length,43)
      const {token,account} = await exchange(ip,'sign-in',{nonce,code:'synthetic-'+i})
      assert.equal(token?.length,43)
      assert.ok(account.accountID)
      assert.equal(account.paid,false)
      assert.equal(account.productID,undefined)
      assert.deepEqual(account.remaining,free)
      profiles.add(account.accountID)
      sessions.push({ip,token,id:account.accountID,issue,exchange})
      const confirmed = await issue(ip,'account',null,token)
      assert.equal(confirmed.accountID,account.accountID)
      elapsed.push(performance.now()-begin)
    }
  })
  const results = await Promise.allSettled(workers)
  for (const result of results) if (result.status==='rejected') throw result.reason
  const ms = performance.now()-start
  assert.equal(exchanges,n)
  assert.equal(profiles.size,n)
  assert.equal(elapsed.length,n)
  const {rows:[counts]} = await pools[0].query(`SELECT
    (SELECT count(*)::int FROM accounts) AS accounts,
    (SELECT count(*)::int FROM sessions) AS sessions,
    (SELECT count(*)::int FROM challenges) AS unused,
    (SELECT sum(attempts)::int FROM login_windows) AS attempts,
    (SELECT count(*)::int FROM usage) AS charges`)
  assert.deepEqual(counts,{accounts:n,sessions:n,unused:0,attempts:2*n,charges:0})
  elapsed.sort((a,b)=>a-b)
  console.log({profiles:n,sources,parallel,loginsPerSecond:Math.round(n*1000/ms),
    p50ms:Math.round(elapsed[4999]),p95ms:Math.round(elapsed[9499])})

  // With every grant due at once, an incomplete identity response must
  // block access across both tasks without forcing a second login wave.
  assert.equal(checks,0)
  await pools[0].query("UPDATE accounts SET verified_at=now()-interval '25 hours'")
  for (const interrupted of [true,false]) {
    outage = interrupted
    checks = 0
    cursor = 0
    const started = performance.now()
    const requests = Array.from({length:parallel},async()=>{
      while (cursor<n) {
        const {ip,token,id,issue,exchange} = sessions[cursor++]
        if (interrupted) {
          const denied = await issue(ip,'account',null,token,503)
          assert.deepEqual(denied,{error:'temporarily_unavailable'})
        } else {
          const restored = await exchange(ip,'account',null,token)
          assert.equal(restored.accountID,id)
          assert.deepEqual(restored.remaining,free)
        }
      }
    })
    for (const result of await Promise.allSettled(requests)) {
      if (result.status==='rejected') throw result.reason
    }
    const duration = performance.now()-started
    assert.equal(checks,n)
    assert.equal(exchanges,n)
    const {rows:[summary]} = await pools[0].query(`SELECT
      (SELECT count(*)::int FROM accounts WHERE verified_at<=now()-interval '24 hours') AS due,
      (SELECT count(*)::int FROM sessions) AS sessions,
      (SELECT count(*)::int FROM usage) AS charges`)
    assert.deepEqual(summary,{due:interrupted?n:0,sessions:n,charges:0})
    console.log({interrupted,checks,...summary,elapsedMs:Math.round(duration)})
  }
})
