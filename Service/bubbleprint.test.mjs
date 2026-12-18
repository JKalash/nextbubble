import {test} from 'node:test'
import assert from 'node:assert/strict'
import {randomBytes,randomUUID} from 'node:crypto'
import {once} from 'node:events'
import {readFile} from 'node:fs/promises'
import pg from 'pg'
import {store} from './store.mjs'
import {api} from './http.mjs'

const socket=process.env.NB_TEST_SOCKET
const token=randomBytes(32).toString('base64url')
const id=randomBytes(16).toString('base64url')
const ciphertext=randomBytes(69).toString('base64url')
async function fixture(t,db) {
  const server=api({db,identity:{revoke:async()=>{}}})
  server.listen(0,'127.0.0.1')
  await once(server,'listening')
  t.after(()=>server.shutdown())
  const url='http://127.0.0.1:'+server.address().port+'/v1/'
  return (method,user,link='',body,route='bubbleprints')=>fetch(url+route+link,{
    method,body:JSON.stringify(body),headers:{'content-type':'application/json','idempotency-key':randomUUID(),
      ...(user?{authorization:'Bearer '+user}:{})}
  })
}

test('link boundaries, auth, CORS, separate request limits and abuse throttles',async t=>{
  t.mock.method(Date,'now',()=>1800000000000) // Avoid crossing the minute boundary during the burst.
  let creates=0, reads=0
  const send=await fixture(t,{
    account:async()=>({id:'synthetic'}),
    fetchLink:async()=>{reads++;return ciphertext},
    createLink:async(_,bytes,days)=>{creates++;assert.equal(bytes.length,262144);assert.equal(days,30);return {id}}
  })
  for(const method of ['GET','POST','DELETE']) assert.equal((await send(method)).status,401)
  assert.equal((await send('DELETE',null,'/'+id)).status,401)
  for(const bad of [{days:0},{days:31},{days:2.5},{key:'never transmit a key'},{ciphertext:'abc'}]){
    assert.equal((await send('POST',token,'',{ciphertext,...bad})).status,400)
  }
  const bytes=randomBytes(262144).toString('base64url')
  assert.equal((await send('POST',token,'',{ciphertext:bytes,days:30})).status,200)
  assert.equal((await send('POST',token,'',{ciphertext})).status,429)
  assert.equal(creates,1)
  assert.equal((await send('POST',token,'',{text:'x'.repeat(160001)},'assist')).status,413)
  assert.equal((await send('POST',token,'',{kind:'guidance',voiceStudy:['x'.repeat(160001)]},'assist')).status,400)
  assert.equal((await send('GET',null,'/'+id+'?key=x')).status,401)
  for(let n=0;n<60;n++){
    const response=await send('GET',null,'/'+id)
    assert.equal(response.status,200)
    assert.equal(response.headers.get('access-control-allow-origin'),'https://nextbubble.app')
    assert.equal(response.headers.get('cache-control'),'no-store')
    assert.deepEqual(await response.json(),{ciphertext})
  }
  assert.equal((await send('GET',null,'/'+id)).status,429)
  assert.equal(reads,60)
})

test('links use isolated account incarnations, immediate expiry and erasure',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool=new pg.Pool({host:socket,database:'postgres',options:'-c search_path=bubbleprint_test',max:5})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA bubbleprint_test')
  const schema=await readFile(new URL('schema.sql',import.meta.url),'utf8')
  await pool.query(schema)
  await pool.query('DROP TABLE bubbleprint_links')
  const db=store(pool,randomBytes(32),{free:{reply:2},global:10})
  const binding={stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
  await db.bind(binding)
  await assert.rejects(db.fetchLink(id),{status:503})
  await pool.query(schema)
  await db.bind(binding)
  const signIn=subject=>db.signIn({subject,refreshToken:'fictional'})
  const alice=await signIn('alice'), bob=await signIn('bob')
  const send=await fixture(t,db)
  const response=await send('POST',alice,'',{ciphertext})
  assert.equal(response.status,200)
  const link=await response.json()
  assert.match(link.id,/^[a-zA-Z0-9_-]{22}$/)
  assert.ok(Math.abs(Date.parse(link.expires)-Date.now()-604800000)<10000)
  assert.deepEqual(await (await send('GET',alice)).json(),{links:[link]})
  assert.deepEqual(await (await send('GET',bob)).json(),{links:[]})
  assert.equal((await send('DELETE',bob,'/'+link.id)).status,200)
  assert.deepEqual(await (await send('GET',null,'/'+link.id)).json(),{ciphertext})
  assert.equal((await send('DELETE',alice,'/'+link.id)).status,200)
  assert.equal((await send('GET',null,'/'+link.id)).status,404)
  const own=await db.createLink(bob,Buffer.from(ciphertext,'base64url'),1)
  const burst=await Promise.allSettled(Array.from({length:12},()=>db.createLink(alice,randomBytes(48),1)))
  assert.equal(burst.filter(r=>r.reason?.status===429).length,2)
  assert.equal((await db.listLinks(alice)).length,10)
  assert.equal((await send('DELETE',alice)).status,200)
  assert.deepEqual(await db.listLinks(alice),[])
  assert.equal(await db.fetchLink(own.id),ciphertext)
  await pool.query("UPDATE bubbleprint_links SET created=now()-interval '2 days', expires=now()-interval '1 second'")
  await assert.rejects(db.fetchLink(own.id),{status:404})
  assert.deepEqual(await db.listLinks(bob),[])
  await db.clean()
  assert.equal((await pool.query('SELECT FROM bubbleprint_links')).rowCount,0)
  const doomed=await db.createLink(alice,randomBytes(48),1)
  const removal=t.mock.method(db,'remove')
  assert.equal((await send('DELETE',alice,'','', 'account')).status,200)
  await assert.rejects(db.fetchLink(doomed.id),{status:404})
  await assert.rejects(db.createLink(alice,randomBytes(48),1),{status:401})
  // HTTP acknowledges erasure before the background Apple revocation finishes.
  // Re-registration is blocked until that job clears its pending record.
  assert.equal(removal.mock.callCount(),1)
  assert.equal(await removal.mock.calls[0].result,true)
  assert.deepEqual(await db.listLinks(await signIn('alice')),[])
})
