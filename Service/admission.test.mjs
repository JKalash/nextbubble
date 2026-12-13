import assert from 'node:assert/strict'
import {randomBytes} from 'node:crypto'
import {readFile} from 'node:fs/promises'
import {test} from 'node:test'
import {setTimeout as delay} from 'node:timers/promises'
import pg from 'pg'
import {api} from './http.mjs'
import {store} from './store.mjs'

const socket = process.env.NB_TEST_SOCKET
test('One login budget through a rolling update',{skip:!socket,timeout:100000},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const master = randomBytes(32)
  const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
  const pool = new pg.Pool({host:socket,database:'postgres',max:8,options:'-c search_path=login_tests'})
  await pool.query('CREATE SCHEMA login_tests')
  const schema = await readFile(new URL('schema.sql',import.meta.url),'utf8')
  await pool.query(schema)
  const servers = []
  t.after(async()=>{
    await Promise.all(servers.map(s=>s.shutdown()))
    await pool.end()
  })
  let appleCalls = 0
  const freshStore = ()=>store(pool,master,{free:{reply:1},global:10})
  async function replica() {
    const db = freshStore()
    await db.bind(binding)
    const server = api({db,privateALB:true,identity:{async signIn(){
      appleCalls++
      return {subject:'synthetic',refreshToken:'fictional'}
    }}})
    await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
    servers.push(server)
    return async (ip,nonce)=>{
      const url = 'http://127.0.0.1:'+server.address().port+'/v1/'+(nonce?'sign-in':'challenge')
      const response = await fetch(url,{method:'POST',
        headers:{'content-type':'application/json','x-forwarded-for':ip},
        body:nonce?JSON.stringify({code:'fixture',nonce}):undefined})
      return {status:response.status,...await response.json()}
    }
  }
  const a = await replica(), b = await replica()
  const other = '198.51.100.41'
  const window = async()=> (await pool.query("SELECT date_trunc('minute',clock_timestamp()) AS started")).rows[0].started.getTime()
  await t.test('Competing tasks, a replacement and a separate source',async()=>{
    // Retry once if the minute actually changed while the requests were running.
    for (let attempt=0;attempt<2;attempt++) {
      // A run straddling a minute can spend part of the next minute's
      // allowance on both replicas. Retry the full race with a fresh source.
      const source = attempt === 0 ? '198.51.100.40' : '198.51.100.42'
      const start = await window()
      const before = appleCalls
      const first = await a(source)
      assert.equal(first.status,200)
      assert.equal((await b(source,first.nonce)).status,200)
      const pending = await b(source)
      assert.equal(pending.status,200)
      for (let i=0;i<37;i++) {
        const responses = await Promise.all(Array.from({length:8},(_,j)=>
          (j%2?a:b)('192.0.2.'+(j+1)+', '+source)))
        for (const result of responses) assert.equal(result.status,200)
      }
      // 299 requests made. Eight simultaneous claims for the last slot.
      const last = await Promise.all(Array.from({length:8},(_,j)=>(j%2?a:b)(source)))
      const replacement = await replica()
      const denied = await replacement(source,pending.nonce)
      const independent = await replacement(other)
      if (start !== await window()) continue
      assert.equal(last.filter(r=>r.status===200).length,1)
      assert.equal(last.filter(r=>r.status===429 && r.error==='slow_down').length,7)
      assert.deepEqual(denied,{status:429,error:'slow_down'})
      assert.equal(appleCalls-before,1)
      assert.equal(independent.status,200)
      // No consumed challenge or Apple exchange on a denied request.
      assert.equal((await a(other,pending.nonce)).status,200)
      return
    }
    assert.fail('Could not complete the overlap check within one minute')
  })

  await t.test('A missing counter never permits unmetered login or consumes the nonce',async()=>{
    const pending = await a(other)
    const before = appleCalls
    await pool.query('DROP TABLE login_windows')
    await assert.rejects(freshStore().bind(binding),{code:'42P01'})
    assert.equal((await b(other)).status,503)
    assert.equal((await b(other,pending.nonce)).status,503)
    assert.equal(appleCalls,before)
    await pool.query(schema)
    await pool.query(schema)
    await freshStore().bind(binding)
    assert.equal((await b(other,pending.nonce)).status,200)
  })

  await t.test('Counters have no account or plaintext source field and expire independently of challenges',async()=>{
    const {rows} = await pool.query('SELECT * FROM login_windows')
    assert.equal(rows.length,1)
    assert.deepEqual(Object.keys(rows[0]),['minute','source_tag','attempts'])
    assert.equal(rows[0].source_tag.length,32)
    assert.equal(rows[0].attempts,1)
    const db = freshStore()
    const nonce = await db.challenge()
    await pool.query('UPDATE login_windows SET minute=minute-1')
    await db.clean()
    assert.equal((await pool.query('SELECT * FROM login_windows')).rowCount,0)
    await db.consume(nonce)
    await pool.query('ALTER TABLE login_windows SET LOGGED')
    await assert.rejects(db.bind(binding),/runtime/)
    await pool.query('ALTER TABLE login_windows SET UNLOGGED')
    await db.bind(binding)
  })

  if (process.env.NB_TEST_LOGIN_ROLLOVER==='1') await t.test('A real database minute rotates tags, renews one slot and allows cleanup',async()=>{
    const source = '198.51.100.40'
    const db = freshStore()
    const tag = async()=> (await pool.query('SELECT source_tag FROM login_windows ORDER BY minute DESC LIMIT 1')).rows[0].source_tag
    await db.admitLogin(source,1)
    const previous = await tag()
    const {rows:[clock]} = await pool.query(
      'SELECT ((minute+1)*60-extract(epoch FROM clock_timestamp()))::float8 AS seconds FROM login_windows')
    await delay(Math.max(0,Math.ceil(clock.seconds*1000))+25)
    await freshStore().admitLogin(source,1)
    await assert.rejects(db.admitLogin(source,1),{status:429,message:'slow_down'})
    const current = await tag()
    assert.notDeepEqual(previous,current)
    assert.equal((await pool.query('SELECT * FROM login_windows')).rowCount,2)
    await db.clean()
    assert.equal((await pool.query('SELECT * FROM login_windows')).rowCount,1)
    assert.deepEqual(await tag(),current)
  })
})
