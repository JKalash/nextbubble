import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import {test} from 'node:test'
import pg from 'pg'
import {sandboxBilling} from './revenuecat.mjs'
import {providerBudget} from './revenuecat-provider.mjs'

// A virtual clock makes several hours of subscription checks reproducible.
// Exercise the same claim, grant and rate queries as the service. This is
// a capacity model, not an HTTP latency test. One event runs at a time.
if (process.env.BILLING_SESSIONS==='1') test('repeated paid sessions across multiple verification windows',{timeout:240000},async t=>{
  const host=process.env.NB_TEST_SOCKET
  assert.match(host,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const client=new pg.Client({host,database:'postgres'})
  await client.connect()
  t.after(()=>client.end())
  await client.query('BEGIN; CREATE SCHEMA session_model; SET LOCAL search_path=session_model')
  for (const file of ['schema.sql','revenuecat.sql']) {
    await client.query(await readFile(new URL(file,import.meta.url),'utf8'))
  }
  const n=10000, visits=8, start=Date.UTC(2030,0,1)
  const {rows}=await client.query(`WITH people AS (
    INSERT INTO accounts(subject,encrypted_refresh)
    SELECT int4send(i),int4send(i) FROM generate_series(1,$1::int) i RETURNING incarnation
  ) INSERT INTO rc_access(profile) SELECT incarnation FROM people RETURNING profile`,[n])
  let time=start
  const prepared=new Map()
  const db={query(sql,values){
    const text=sql.replace(/(?:statement_timestamp|clock_timestamp)\(\)/g,()=>'$'+(values.length+1)+'::timestamptz')
    if (!prepared.has(text)) prepared.set(text,'session'+prepared.size)
    return client.query({name:prepared.get(text),text,values:text===sql?values:[...values,new Date(time)]})
  }}
  const elevated=process.env.BILLING_CONFIRMED_BENCH==='1'
  const daily=process.env.BILLING_DAILY_BENCH==='1'
  // Combining the flags models a 50% quota increase for the same day.
  const rpm=elevated ? (daily ? 720 : 2400) : 480
  const spacing=Math.ceil(72000/rpm)
  for (const minutes of daily ? [1440] : elevated ? [15] : [180,60,15]) {
    const expiresAt=new Date(start+86400000)
    await client.query("UPDATE rc_limits SET scheduled_until='-infinity'")
    await client.query(`UPDATE rc_access SET subscription=customer::text,plan='annual',period='paid',
      renews=true,checked_at=$1,attempted_at=$1,expires_at=$2`,[new Date(start-3600000),expiresAt])
    const budget=providerBudget(db,rpm,()=>time)
    const counts=()=>({required:0,background:0,interactive:0})
    const reads=counts(), refused=counts()
    const billing=sandboxBilling(db,{webhookKey:'fictional'},async(id,signal,priority)=>{
      // Omit the optional brief queue. Simulated time cannot advance
      // while a waiter sleeps. A refused slot stays refused this turn.
      try { await budget.reserve('customer',priority) }
      catch (error) {
        if (error.message!=='Invalid RevenueCat response') throw error
        refused[priority]++
        throw error
      }
      // Only a successful synthetic lookup confirms the hypothetical
      // quota. Even the elevated run starts with the default cold probe.
      budget.observe('customer',String(rpm))
      reads[priority]++
      return {plan:'annual',subscriptionID:id,expiresAt,period:'paid',renews:true}
    })
    let seed=827
    const events=[]
    function offset(minutes) {
      seed=(Math.imul(seed,1664525)+1013904223)>>>0
      return Math.floor(seed/2**32*minutes*60000)
    }
    function session(profile,first) {
      for (let visit=0;visit<visits;visit++) events.push({profile,visit,at:first+visit*90000})
    }
    for (const [i,{profile}] of rows.entries()) {
      if (!daily) {
        session(profile,start+offset(minutes))
        continue
      }
      // Three sessions per account. Stress an evening peak while normal
      // traffic continues and explicit status checks share the same key.
      session(profile,start+offset(480))
      session(profile,start+480*60000+offset(480))
      session(profile,start+(i<n/4 ? 1140*60000+offset(15) : 960*60000+offset(460)))
      if (i%10===0) events.push({profile,at:start+1140*60000+offset(15),interactive:true})
    }
    const affected=new Set()
    const missed=Array(visits).fill(0)
    let peakVisits=0, peakMisses=0
    for (const {at,profile,visit,interactive} of events.sort((a,b)=>a.at-b.at)) {
      time=at
      if (interactive) {
        const before=refused.interactive
        try { await billing.refresh(profile,true) }
        catch (error) { if (before===refused.interactive) throw error }
        continue
      }
      const peak=daily && time>=start+1140*60000 && time<start+1155*60000
      if (peak) peakVisits++
      const before=refused.required+refused.background
      try { await billing.refresh(profile) }
      catch (error) { if (before===refused.required+refused.background) throw error }
      const result=await billing.access(db,profile)
      if (!result.revenueCat) {
        assert.equal(result.billingVerificationPending,true)
        if (peak) peakMisses++
        missed[visit]++
        affected.add(profile)
      } else {
        const deadline=result.revenueCat.verifiedUntil.getTime()
        assert.ok(deadline>time && deadline<=time+300000)
      }
    }
    assert.equal(missed.reduce((a,b)=>a+b),refused.required)
    assert.ok(reads.required>=n-missed[0])
    if (daily) {
      assert.equal(events.length,n*visits*3+n/10)
      assert.equal(reads.interactive+refused.interactive,n/10)
      assert.ok(peakVisits>=n/4)
      assert.equal(refused.interactive,0)
      if (elevated) assert.equal(peakMisses,0)
      console.log(JSON.stringify({peakVisits,peakMisses}))
    }
    assert.ok(reads.required+reads.background+reads.interactive<=Math.floor((daily ? 9000 : 3600)/spacing)+Math.floor((time-start)/spacing))
    if (minutes===180 || elevated) assert.equal(affected.size,0)
    if (minutes===15 && !elevated) assert.ok(affected.size>0)
    console.log(JSON.stringify({minutes,rpm,reads,refused,missed,affected:affected.size}))
  }
  await client.query('ROLLBACK')
})
