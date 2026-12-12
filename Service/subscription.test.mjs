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
const hour = 3600000
const when = hours => new Date(Date.now()+hours*hour)
const active = originalID => ({originalID,expiresAt:when(48)})
const inactive = originalID => ({originalID,expiresAt:new Date(0)})

test('Subscription lifecycle with PostgreSQL and a synthetic StoreKit provider',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool = new pg.Pool({host:socket,database:'postgres',max:4,options:'-c search_path=purchase_tests'})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA purchase_tests')
  await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
  const master = randomBytes(32)
  const limits = {free:{reply:1},plus:{reply:10},global:100,salesEnabled:true}
  const db = store(pool,master,limits)
  const login = subject=>db.signIn({subject,refreshToken:'fictional'})
  const identity = {
    subscription: async ({transaction})=>transaction === 'old' ? inactive(transaction) : active(transaction)
  }
  async function listen(config) {
    const server = api({identity,plus:limits.plus,...config})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    t.after(()=>{server.close();server.closeAllConnections()})
    return async (token,transaction)=>{
      const url = 'http://127.0.0.1:'+server.address().port+'/v1/'+(transaction?'subscription':'account')
      const result = await fetch(url,{headers:{authorization:'Bearer '+token,'content-type':'application/json'},
        method:transaction?'POST':'GET',body:transaction?JSON.stringify({transaction}):undefined})
      assert.equal(result.status,200)
      return result.json()
    }
  }
  const query = await listen({db,productID:'example.plus'})

  for (const [name,checked,expiry] of [
    ['just renewed',-1,-0.01], ['returned days later',-96,-72], ['recovered from billing retry',-2,null]
  ]) {
    await t.test(name+' gets one check shared across simultaneous requests',async()=>{
      const token = await login(name)
      const user = await db.account(token)
      const originalID = randomUUID()
      await db.subscription(user,{originalID,expiresAt:expiry===null?new Date(0):when(expiry)},when(checked))
      const probes = []
      identity.refreshSubscription = async request=>{
        probes.push(request)
        await pause(40)
        return active(request.originalID)
      }
      const accounts = await Promise.all(Array.from({length:8},()=>query(token)))
      assert.equal(accounts.every(info=>info.paid && info.remaining.reply===10),true)
      assert.equal((await query(token)).paid,true)
      assert.deepEqual(probes,[{accountID:user.id,originalID}])
    })
  }
  await t.test('a confirmed refund drops paid capacity without repeated checks',async()=>{
    const token = await login('refunded')
    await db.subscription(await db.account(token),active('refunded'),when(-7))
    await db.reserve(token,randomUUID(),'reply')
    let probes = 0
    identity.refreshSubscription = async ({originalID})=>{ probes++; return inactive(originalID) }
    assert.equal((await query(token)).paid,false)
    await assert.rejects(db.reserve(token,randomUUID(),'reply'),{message:'daily_limit'})
    assert.equal((await query(token)).remaining.reply,0)
    assert.equal(probes,1)
  })
  await t.test('an outage cannot extend an expired grant, hammer Apple, or block a manual restore',async()=>{
    const token = await login('outage')
    await db.subscription(await db.account(token),{originalID:'outage',expiresAt:when(-1)},when(-8))
    let probes = 0
    identity.refreshSubscription = async ()=>{ probes++; throw new Error('offline') }
    for (let i=0;i<4;i++) assert.equal((await query(token)).paid,false)
    assert.equal(probes,1)
    assert.equal((await query(token,'outage')).paid,true)
  })
  await t.test('a restore of an inactive older purchase cannot displace the current one',async()=>{
    const token = await login('restore')
    assert.equal((await query(token,'current')).paid,true)
    assert.equal((await query(token,'old')).paid,true)
    assert.equal((await db.account(token)).original_id,'current')
    await db.remove(token,async()=>{})
    const recreated = await login('restore')
    assert.equal((await query(recreated)).paid,false)
    assert.equal((await query(recreated,'current')).paid,true)
  })
  await t.test('late polling of a previous purchase cannot replace a different verified chain',async()=>{
    const token = await login('race')
    const user = await db.account(token)
    await db.subscription(user,active('previous'),when(-8))
    const previous = await db.account(token)
    await db.subscription(user,active('replacement'),when(-1))
    await db.subscription(previous,active('previous'),new Date(),{refresh:true})
    assert.equal((await db.account(token)).original_id,'replacement')
  })
  await t.test('a concurrent inactive restore cannot suppress a valid purchase of another chain',async()=>{
    const token = await login('concurrent-restore')
    const user = await db.account(token)
    await db.subscription(user,inactive('retired'),when(-1))
    await db.subscription(user,active('current-plan'),when(-2))
    assert.equal((await db.status(token)).paid,true)
    // Keep the ordering fence on the same chain after a refund.
    await db.subscription(user,inactive('current-plan'),new Date())
    await db.subscription(user,active('current-plan'),when(-0.5))
    assert.equal((await db.status(token)).paid,false)
  })
  await t.test('a closed stage ignores stale paid history and refuses paid writes',async()=>{
    const token = await login('free')
    const user = await db.account(token)
    await db.subscription(user,active('legacy'),when(-8))
    let probes = 0
    identity.refreshSubscription = async ()=>{ probes++; return active('legacy') }
    const closed = store(pool,master,{...limits,salesEnabled:false})
    const pilot = await listen({db:closed})
    const profile = await pilot(token)
    assert.equal(profile.paid,false)
    assert.equal(profile.appAccountToken,undefined)
    assert.equal(probes,0)
    await assert.rejects(closed.subscription(user,active('legacy'),new Date()),{status:403})
  })
})
