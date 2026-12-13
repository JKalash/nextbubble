import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { randomBytes, randomUUID } from 'node:crypto'
import { once } from 'node:events'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import pg from 'pg'
import { api } from './http.mjs'
import { store } from './store.mjs'

const socket = process.env.NB_TEST_SOCKET
test('Private pilot access is scoped to the profile, never a purchase', {skip:!socket}, async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const admin = new pg.Pool({host:socket,database:'postgres'})
  t.after(()=>admin.end())
  await admin.query('CREATE DATABASE pilot_test')
  const pool = new pg.Pool({host:socket,database:'pilot_test'})
  t.after(()=>pool.end())
  const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
  await pool.query(schema)
  const master = randomBytes(32)
  const free = {reply:1,guidance:1,translation:2}
  const plus = {reply:4,guidance:3,translation:8}
  const limits = {privatePilot:true,salesEnabled:false,free,plus,global:2}
  const db = store(pool,master,limits)
  const replica = store(pool,master,limits)
  const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
  await db.bind(binding)
  const login = subject=>db.signIn({subject,refreshToken:'fictional'})
  const token = await login('tester')
  const second = await login('tester')
  const other = await login('other')
  const user = await db.account(token)
  const profile = user.incarnation
  const operator = (id,days,ok=true)=>{
    const script = fileURLToPath(new URL('../Deployment/pilot-access.sql',import.meta.url))
    const result = spawnSync('psql',['-X','-w','-h',socket,'-d','pilot_test','-f',script],
      {input:id+'\n'+days+'\n',encoding:'utf8',env:{PATH:process.env.PATH,HOME:socket}})
    assert.ifError(result.error)
    assert.equal(result.status===0,ok,result.stderr)
  }
  const server = api({db:replica,identity:{},plus})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>{server.close();server.closeAllConnections()})
  const get = async (bearer=second)=>{
    const response = await fetch('http://127.0.0.1:'+server.address().port+'/v1/account',
      {headers:{authorization:'Bearer '+bearer}})
    assert.equal(response.status,200)
    return response.json()
  }
  const spend = async()=>{
    const request = randomUUID()
    await db.reserve(token,request,'reply')
    await db.complete(user,request)
  }
  await spend()
  await assert.rejects(spend(),{message:'daily_limit'})
  assert.equal((await get()).pilotEligible,true)
  assert.equal((await get()).testerUntil,undefined)
  operator(profile,7)
  await pool.query(schema)
  await replica.bind(binding)
  const status = await get()
  assert.equal(status.accountID,profile)
  assert.equal(status.paid,false)
  assert.equal(status.productID,undefined)
  assert.equal(status.appAccountToken,undefined)
  assert.deepEqual(status.cap,plus)
  assert.equal(status.remaining.reply,3)
  assert.deepEqual((await get(other)).cap,free)
  for (const flags of [{privatePilot:false},{salesEnabled:true}]) {
    const isolated = await store(pool,master,{...limits,...flags}).status(token)
    assert.equal(isolated.pilotEligible,undefined)
    assert.equal(isolated.testerUntil,undefined)
    assert.deepEqual(isolated.cap,free)
  }
  operator(profile,90)
  assert.ok(Date.parse((await get()).testerUntil)>Date.parse(status.testerUntil))
  for (const days of [-1,91,'2.5','']) operator(profile,days,false)
  operator(user.id,7,false)
  operator(randomUUID(),7,false)
  await spend()
  await assert.rejects(spend(),{message:'capacity'})
  operator(profile,0)
  assert.equal((await get()).remaining.reply,0)
  await assert.rejects(spend(),{message:'daily_limit'})
  operator(profile,1)
  await pool.query("UPDATE pilot_access SET granted_at=now()-interval '1 hour',expires_at=now()")
  assert.deepEqual((await get()).cap,free)
  await assert.rejects(spend(),{message:'daily_limit'})
  operator(profile,2)
  await db.remove(token,async()=>{})
  assert.equal((await pool.query('SELECT 1 FROM pilot_access')).rowCount,0)
  const fresh = await get(await login('tester'))
  assert.notEqual(fresh.accountID,profile)
  assert.deepEqual(fresh.cap,free)
  operator(profile,2,false)
})
