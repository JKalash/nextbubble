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
  const master = randomBytes(32)
  function connect() {
    const pool = new pg.Pool({host:socket,database:'postgres',max:connections,
      options:'-c search_path='+schema,connectionTimeoutMillis:3000,statement_timeout:5000})
    t.after(()=>pool.end())
    return pool
  }
  const first = connect()
  await first.query('CREATE SCHEMA '+schema)
  await first.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
  async function replica(pool=connect()) {
    const db = store(pool,master,{free,global,salesEnabled:false})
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
    return {pool,db,server,assist,send,login,replica}
  }
  return replica(first)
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
      assert.equal((await deleting).status,200,'Local erasure must finish before Apple responds')
      await removing.promise
      await assert.rejects(db.account(people[1]),{status:401})
      const event = await send('/v1/apple-events',undefined,{payload:'synthetic'})
      assert.equal(event.status,200)
      assert.equal((await send('/v1/account',people[6],undefined,'DELETE')).status,503)
      assert.equal((await send('/ready',undefined,undefined,'GET')).status,200)
      assert.equal((await send('/ready',people[6])).status,503)
      assert.equal((await send('/v1/account',people[6],undefined,'GET')).status,503)
      finishDelete.resolve()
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

function translationFrame(content,stop=false) {
  const choice = {delta:{content},finish_reason:stop ? 'stop' : null}
  return new TextEncoder().encode('data: '+JSON.stringify({choices:[choice]})+'\n\n')
}

for (const action of ['logout','delete','revoke','expire','terminal','sibling']) {
  test('Translation checks across replicas after first visible text: '+action,
    {skip:!socket,timeout:10000},async t=>{
      let provider, calls = 0
      const first = await setup(t,'stream_'+action,{
        generate:async()=>new Response(new ReadableStream({start(controller) {
          calls++
          provider = controller
          controller.enqueue(translationFrame('Does'))
        }})),
        identity:{revoke:async()=>{},verifyNotification:async()=>({
          subject:'reader',occurredAt:new Date(Date.now()+1000)
        })}
      })
      const second = await first.replica()
      const token = await first.login('reader')
      const sibling = await second.login('reader')
      const response = await fetch('http://127.0.0.1:'+first.server.address().port+'/v1/assist',{
        method:'POST',signal:AbortSignal.timeout(6000),
        headers:{authorization:'Bearer '+token,'idempotency-key':randomUUID(),'content-type':'application/json'},
        body:JSON.stringify(gloss)
      })
      assert.equal(response.status,200)
      const reader = response.body.getReader()
      const decoder = new TextDecoder()
      let prefix = ''
      while (!prefix.includes('\n\n')) {
        const {value,done} = await reader.read()
        assert.equal(done,false)
        prefix += decoder.decode(value)
      }
      assert.match(prefix,/Does/)
      if (action==='expire') {
        await second.pool.query("UPDATE sessions SET expires=now()-interval '1 second'")
      } else {
        const result = action==='delete' ? await second.send('/v1/account',token,undefined,'DELETE') :
          action==='revoke' ? await second.send('/v1/apple-events',undefined,{payload:'synthetic'}) :
          await second.send('/v1/logout',action==='sibling' ? sibling : token)
        assert.equal(result.status,200)
      }
      provider.enqueue(translationFrame(action==='terminal' ? undefined : ' tomorrow work?',true))
      provider.close()
      let tail = ''
      async function finish() {
        for (;;) {
          const {value,done} = await reader.read()
          if (done) return
          tail += decoder.decode(value)
        }
      }
      const valid = action==='sibling'
      if (valid) {
        await finish()
        assert.match(tail,/tomorrow work.*stop.*\[DONE\]/s)
      } else {
        await assert.rejects(finish(),{name:'TypeError'})
        assert.equal(tail,'')
      }
      await first.server.shutdown()
      const stats = first.server.drainCounters()
      assert.equal(stats.active,0)
      assert.equal(stats.translation_interrupted??0,valid ? 0 : 1)
      assert.equal(stats.assist_incomplete??0,valid ? 0 : 1)
      assert.equal(calls,1)
      const {rows} = await first.pool.query('SELECT pending,billable FROM usage')
      assert.deepEqual(rows,['delete','revoke'].includes(action) ? [] : [{pending:false,billable:valid}])
      assert.equal((await first.pool.query('SELECT requests FROM daily_budget')).rows[0].requests,1)
      if (action==='logout') assert.deepEqual((await second.db.status(sibling)).remaining,free)
    })
}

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

if (process.env.PAIRED === '1') {
  test('Scheduled bilingual copies with real PostgreSQL and synthetic inference delays',
    {skip:!socket,timeout:180000},async t=>{
      const long = {...message,history:Array.from({length:47},(_,i)=>({
        speaker:i%2 ? 'me':'them',text:('Planes de mañana '+i+' ').padEnd(500,'revisar horarios ')
      })).concat(message.history)}
      const generate = async body=>{
        const input = JSON.parse(body.messages[1].content)
        if (body.stream) {
          // Keep the 600 ms budget, but exercise separate delivery checks
          // while replies, translations and account writes share the pool.
          await pause(300)
          const parts = ['Does',' tomorrow',' work','?',undefined]
          return new Response(new ReadableStream({async pull(controller) {
            if (parts.length<5) await pause(75)
            const text = parts.shift()
            controller.enqueue(translationFrame(text,!parts.length))
            if (!parts.length) controller.close()
          }}))
        }
        const delay = input.kind==='guidance' ? 3200 :
          input.history.length===48 ? 3300 : 2200
        await pause(delay)
        return synthetic(body)
      }
      const pilot = await setup(t,'pilot_traffic',{generate})
      const main = await setup(t,'paired_traffic',{generate,connections:12,concurrency:64,global:10000})
      const second = await main.replica()
      const tokens = []
      // Populate the account and session indexes before measuring traffic.
      for (let i=0;i<10000;i+=32) {
        const batch = Array.from({length:Math.min(32,10000-i)},(_,n)=>main.login('tester-'+(i+n)))
        tokens.push(...await Promise.all(batch))
      }
      const pilotUsers = await Promise.all(Array.from({length:36},(_,i)=>pilot.login('pilot-'+i)))
      async function run(workers,users,rate,copies,slots,routing='balanced',offset=0) {
        const {pool} = workers[0]
        const usage = async()=> (await pool.query(`SELECT count(*)::int AS calls,
          count(*) FILTER(WHERE billable AND NOT pending)::int AS charged,
          count(*) FILTER(WHERE pending)::int AS pending FROM usage`)).rows[0]
        const before = await usage()
        const counters = {reply:0,translation:0,guidance:0}
        const latencies = {reply:[],translation:[],guidance:[]}
        const both = [], late = [], routed = workers.map(()=>0)
        const outstanding = workers.map(()=>0)
        let draining, closingAt, closedAfterMs, prior
        const start = performance.now()
        function choose(index) {
          if (routing==='skewed' || routing==='least') {
            // Same 3:1 preference for both runs. In the second, break
            // ties with that preference but always pick the lighter queue.
            const preferred = index%4===3 ? 1 : 0
            return routing==='least' && outstanding[preferred]>outstanding[1-preferred] ? 1-preferred : preferred
          }
          if (routing==='drain' && performance.now()-start>=4000 && !draining) {
            // Withdraw the last worker from routing before closing its listener.
            // Previously accepted translations, replies and usage writes must finish.
            const retiring = workers.at(-1).server
            prior = retiring.drainCounters()
            closingAt = performance.now()
            draining = retiring.shutdown().then(()=>{ closedAfterMs = Math.round(performance.now()-closingAt) })
          }
          return index%(workers.length-(draining ? 1 : 0))
        }
        await Promise.all(Array.from({length:copies},async (_,i)=>{
          const due = start+i*1000/rate
          await pause(Math.max(0,due-performance.now()))
          late.push(performance.now()-due)
          // Both halves of a copy use one account, even on different instances.
          const token = users[((i+offset)*7919)%users.length]
          const ask = i%5===0 ? long : message
          async function send(input,worker) {
            const began = performance.now()
            const target = choose(worker)
            routed[target]++
            outstanding[target]++
            const {status,text} = await workers[target].assist(token,input).finally(()=>{ outstanding[target]-- })
            const done = performance.now()
            if (status===503) {
              assert.equal(JSON.parse(text).error,'capacity')
              counters[input.kind]++
              return null
            }
            assert.equal(status,200)
            if (input.kind==='translation') {
              const frames = text.trim().split('\n\n')
              assert.equal(frames.pop(),'data: [DONE]')
              const choices = frames.map(frame=>JSON.parse(frame.slice(6)).choices[0])
              assert.equal(choices.pop().finish_reason,'stop')
              assert.deepEqual(choices.map(choice=>choice.delta.content),['Does',' tomorrow',' work','?'])
            } else assert.equal(JSON.parse(JSON.parse(text).choices[0].message.content).replies.length,3)
            latencies[input.kind].push(done-began)
            return done
          }
          // Alternate arrival order so that neither kind always gets the final slot.
          const [reply,translation] = i%2 ?
            await Promise.all([send(ask,i),send(gloss,i+1)]) :
            (await Promise.all([send(gloss,i+1),send(ask,i)])).reverse()
          if (reply && translation) both.push(Math.max(reply,translation)-due)
          // With two workers, every tenth copy would always land on the same one.
          const even = routing==='balanced' || routing==='drain'
          if (reply && i%10===0) await send({...ask,kind:'guidance'},i+1+(even ? i/10%2 : 0))
        }))
        if (routing==='drain') {
          assert.ok(prior?.active > 0)
          await draining
          assert.equal(workers.at(-1).server.listening,false)
        }
        for (let i=0;i<200 && (await usage()).pending;i++) await pause(5)
        const after = await usage()
        const delivered = Object.values(latencies).reduce((n,a)=>n+a.length,0)
        assert.deepEqual(after,{calls:before.calls+delivered,charged:before.charged+delivered,pending:0})
        const stats = workers.map(w=>w.server.drainCounters())
        // A draining worker may have emitted a partial minute before shutdown.
        // Match every timed response to a result verified by the HTTP client.
        const reports = prior ? [...stats,prior] : stats
        function timed(kind) {
          return reports.flatMap(Object.entries).reduce((n,[key,count])=>
            key.startsWith('timing_'+kind+'_ms_') ? n+count : n,0)
        }
        for (const [kind,list] of Object.entries(latencies)) assert.equal(timed(kind),list.length,kind)
        assert.equal(timed('translation_first'),latencies.translation.length)
        if (prior) {
          const last = stats.at(-1)
          assert.equal(last.active,0)
          last.peak_active = Math.max(last.peak_active,prior.peak_active)
          last.capacity_rejected = (last.capacity_rejected??0)+(prior.capacity_rejected??0)
        }
        const peaks = stats.map(s=>s.peak_active)
        assert.ok(peaks.every(p=>p<=slots))
        const dropped = Object.values(counters).reduce((n,c)=>n+c,0)
        assert.equal(stats.reduce((n,s)=>n+(s.capacity_rejected??0),0),dropped)
        const pct = (values,p)=>Math.round(values.sort((a,b)=>a-b)[Math.ceil(values.length*p)-1])
        console.log('PAIRED',JSON.stringify({accounts:users.length,workers:workers.length,slots,
          routing,routed,retiringActive:prior?.active,closedAfterMs,
          copiesPerSecond:rate,copies,peaks,both:both.length,charged:delivered,rejected:counters,
          p50BothMs:pct(both,0.5),p95BothMs:pct(both,0.95),p95StartLagMs:pct(late,0.95),
          p95ReplyMs:pct(latencies.reply,0.95),p95TranslationMs:pct(latencies.translation,0.95),
          p95GuidanceMs:pct(latencies.guidance,0.95)}))
        return {both:both.length,dropped}
      }
      const trial = await run([pilot],pilotUsers,3,36,12)
      const single = await run([main],tokens,30,300,64)
      const paired = await run([main,second],tokens,30,300,64)
      const skewed = await run([main,second],tokens,30,300,64,'skewed',300)
      const least = await run([main,second],tokens,30,300,64,'least',900)
      const third = await main.replica()
      const drain = await run([main,second,third],tokens,30,300,64,'drain',600)
      assert.ok(skewed.dropped>0)
      assert.deepEqual(least,{both:300,dropped:0})
      assert.deepEqual(drain,{both:300,dropped:0})
      assert.deepEqual(trial,{both:36,dropped:0})
      assert.ok(single.dropped>0)
      assert.deepEqual(paired,{both:300,dropped:0})
    })
}
