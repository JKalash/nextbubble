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
  await t.test('an upgrade preserves prior grants and startup requires both ordering columns',async()=>{
    const binding = {stage:'global',team:'synthetic',bundle:'org.example.offline'}
    await db.bind(binding)
    const token = await login('prior')
    const user = await db.account(token)
    await pool.query("UPDATE accounts SET original_id='prior',paid_until=now()+interval '1 day',checked_at=now() WHERE id=$1",[user.id])
    const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
    for (const column of ['subscription_attempt','subscription_applied']) {
      await pool.query('ALTER TABLE accounts DROP COLUMN '+column)
      try { await assert.rejects(db.bind(binding),{code:'42703'}) }
      finally { await pool.query(schema) }
    }
    const check = await db.beginSubscriptionCheck(user)
    await pool.query(schema)
    await db.bind(binding)
    assert.equal((await db.status(token)).paid,true)
    await db.subscription(user,inactive('prior'),check)
    assert.equal((await db.status(token)).paid,false)
  })
  async function seed(user,purchase,hours) {
    const check = await db.beginSubscriptionCheck(user)
    await db.subscription(user,purchase,{...check,checked:when(hours)})
  }
  const identity = {
    subscription: async ({transaction})=>transaction === 'old' ? inactive(transaction) : active(transaction)
  }
  async function listen(config) {
    const server = api({identity,plus:limits.plus,...config})
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    t.after(()=>{server.close();server.closeAllConnections()})
    return async (token,transaction,expected=200)=>{
      const url = 'http://127.0.0.1:'+server.address().port+'/v1/'+(transaction?'subscription':'account')
      const result = await fetch(url,{headers:{authorization:'Bearer '+token,'content-type':'application/json'},
        method:transaction?'POST':'GET',body:transaction?JSON.stringify({transaction}):undefined})
      assert.equal(result.status,expected)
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
      await seed(user,{originalID,expiresAt:expiry===null?new Date(0):when(expiry)},checked)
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
    const user = await db.account(token)
    await seed(user,active('refunded'),-7)
    const settled = randomUUID()
    await db.reserve(token,settled,'reply')
    await db.complete(user,settled)
    // An unsettled second request cannot restore the first free use.
    await db.reserve(token,randomUUID(),'reply')
    let probes = 0
    identity.refreshSubscription = async ({originalID})=>{ probes++; return inactive(originalID) }
    assert.equal((await query(token)).paid,false)
    await assert.rejects(db.reserve(token,randomUUID(),'reply'),{message:'daily_limit'})
    const after = await query(token)
    assert.equal(after.remaining.reply,0)
    assert.equal(after.held.reply,0)
    assert.equal(probes,1)
  })
  await t.test('an outage cannot extend an expired grant, hammer Apple, or block a manual restore',async()=>{
    const token = await login('outage')
    await seed(await db.account(token),{originalID:'outage',expiresAt:when(-1)},-8)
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
    await seed(user,active('previous'),-8)
    const previous = await db.account(token)
    await seed(user,active('replacement'),-1)
    await db.subscription(previous,active('previous'),await db.beginSubscriptionCheck(previous),{refresh:true})
    assert.equal((await db.account(token)).original_id,'replacement')
  })
  for (const [label,latest,paid] of [
    ['still active',active,true], ['since refunded',inactive,false]
  ]) {
    await t.test('rechecks a delayed purchase against a different inactive chain when '+label,async()=>{
      const token = await login('concurrent-'+label)
      const user = await db.account(token)
      const chain = 'purchase-'+label
      const started = Promise.withResolvers()
      const release = Promise.withResolvers()
      let calls = 0
      const restore = await listen({db,productID:'example.plus',identity:{
        subscription:async ()=>{
          if (++calls > 1) return latest(chain)
          started.resolve()
          await release.promise
          return active(chain)
        }
      }})
      const pending = restore(token,'proof')
      try {
        await Promise.race([started.promise,pending.then(()=>assert.fail('expected a restore'))])
        if (!paid) {
          await seed(user,inactive(chain),0)
          await seed(user,active('other-'+label),0)
        }
        await seed(user,inactive('other-'+label),0)
      } finally { release.resolve() }
      assert.equal((await pending).paid,paid)
      assert.equal((await db.status(token)).paid,paid)
      assert.equal(calls,2)
    })
  }
  await t.test('a second conflict leaves the transaction retryable without granting stale time',async()=>{
    const token = await login('conflict')
    const user = await db.account(token)
    let calls = 0
    const restore = await listen({db,productID:'example.plus',identity:{
      subscription:async ()=>{
        calls++
        await seed(user,inactive('competing'),0)
        return active('delayed')
      }
    }})
    assert.deepEqual(await restore(token,'proof',503),{error:'temporarily_unavailable'})
    assert.equal(calls,2)
    assert.equal((await db.status(token)).paid,false)
    assert.equal((await query(token,'delayed')).paid,true)
  })
  for (const [name,first,last,paid] of [
    ['refund',active,inactive,false], ['renewal',inactive,active,true]
  ]) {
    await t.test('a delayed poll cannot undo a same-millisecond '+name+' on another replica',async t=>{
      const token = await login('replica-'+name)
      const user = await db.account(token)
      const chain = 'overlap-'+name
      await seed(user,active(chain),-8)
      const started = Promise.withResolvers()
      const release = Promise.withResolvers()
      const poll = await listen({db,productID:'example.plus',identity:{
        refreshSubscription:async ({originalID})=>{
          started.resolve()
          await release.promise
          return first(originalID)
        }
      }})
      const restore = await listen({db:store(pool,master,limits),productID:'example.plus',identity:{
        subscription:async ()=>last(chain)
      }})
      t.mock.timers.enable({apis:['Date'],now:Date.now()})
      const pending = poll(token)
      try {
        await Promise.race([started.promise,pending.then(()=>assert.fail('expected a poll'))])
        assert.equal((await restore(token,'proof')).paid,paid)
      } finally { release.resolve() }
      assert.equal((await pending).paid,paid)
      assert.equal((await db.status(token)).remaining.reply,paid?10:1)
    })
  }
  await t.test('a later failed check cannot discard a successful restore or advance its freshness',async()=>{
    const token = await login('interrupted')
    const user = await db.account(token)
    const earlier = await db.beginSubscriptionCheck(user)
    await db.beginSubscriptionCheck(user) // No verified response.
    assert.equal((await db.account(token)).checked_at,null)
    await db.subscription(user,active('interrupted'),earlier)
    assert.equal((await db.status(token)).paid,true)
    assert.deepEqual((await db.account(token)).checked_at,earlier.checked)
  })
  await t.test('a closed stage ignores stale paid history and refuses paid writes',async()=>{
    const token = await login('free')
    const user = await db.account(token)
    await seed(user,active('legacy'),-8)
    let probes = 0
    identity.refreshSubscription = async ()=>{ probes++; return active('legacy') }
    const closed = store(pool,master,{...limits,salesEnabled:false})
    const pilot = await listen({db:closed})
    const profile = await pilot(token)
    assert.equal(profile.paid,false)
    assert.equal(profile.appAccountToken,undefined)
    assert.equal(probes,0)
    await assert.rejects(closed.beginSubscriptionCheck(user),{status:403})
    const check = await db.beginSubscriptionCheck(user)
    await assert.rejects(closed.subscription(user,active('legacy'),check),{status:403})
  })
})
