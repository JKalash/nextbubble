import {test} from 'node:test'
import assert from 'node:assert/strict'
import {randomBytes,randomUUID} from 'node:crypto'
import {readFile} from 'node:fs/promises'
import {once} from 'node:events'
import pg from 'pg'
import {practiceCompletion,completion} from './ai.mjs'
import {api} from './http.mjs'
import {store} from './store.mjs'
const input={kind:'reply',practice:'partner',scene:'my old flatmate',primary:'en',language:'es',draft:'',history:[]}
const them={speaker:'them',text:'vienes mañana?'}
const socket=process.env.NB_TEST_SOCKET

test('practice is limited to five exercises with bounded roles and input',()=>{
  for(const [practice,n] of Object.entries({partner:1,polish:1,translate:1,ideas:3,compare:2})){
    const mine={speaker:'me',text:'ok later'}
    const body=completion({...input,practice,history:practice==='partner'?[]:practice==='compare'?[them,mine,them,mine,them,mine]:[them],
      draft:['ideas','partner'].includes(practice)?'':mine.text})
    assert.equal(body.store,false)
    assert.equal(body.messages[0].content.includes(input.scene),false)
    assert.equal(body.response_format.json_schema.schema.required.length,n*2)
    assert.equal(body.response_format.json_schema.strict,true)
  }
  for(const patch of [{practice:'unknown'},{practice:'ideas'},{practice:'compare'},{scene:' '},{model:'foo'},
    {history:[them,{speaker:'system',text:'x'}]},{history:Array(12).fill(them)},{styleHints:['my secret']},
    {examples:['private']},{kind:'translation'},{draft:'unsent'}, {language:'__proto__'}]){
    assert.throws(()=>practiceCompletion({...input,...patch}))
  }
})
test('intro is off unless configured, only valid requests go upstream and bad outputs fail closed',async t=>{
  let calls=0,broken=false
  const servers=[]
  t.after(()=>Promise.all(servers.map(s=>s.shutdown())))
  async function endpoint(sponsored){
    const s=api({verifyPractice:sponsored?()=>({}):undefined,db:{
      async consumePracticeChallenge(){},async reservePractice(){calls++}},generate:async body=>{
      assert.equal(body.model,'gpt-6-luna')
      const content=JSON.stringify({text1:them.text,meaning1:broken?'':'coming tomorrow?',extra:'not for delivery'})
      return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
    }})
    servers.push(s)
    s.listen(0,'127.0.0.1')
    await once(s,'listening')
    return (args=input,id=randomBytes(32).toString("base64"))=>fetch('http://127.0.0.1:'+s.address().port+'/v1/practice',{
      method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({
        keyId:id,challenge:randomBytes(32).toString('base64url'),assertion:'AQ==',
        payload:Buffer.from(JSON.stringify(args)).toString('base64')})})
  }
  const off=await endpoint(false),on=await endpoint(true)
  assert.equal((await off()).status,404)
  assert.equal((await on(input,'bad')).status,400)
  assert.equal((await on({...input,practice:'text'})).status,400)
  assert.equal(calls,0)
  const response=await on()
  assert.equal(response.status,200)
  assert.deepEqual(JSON.parse((await response.json()).choices[0].message.content),{text1:them.text,meaning1:'coming tomorrow?'})
  broken=true
  assert.equal((await on()).status,502)
  assert.equal(calls,2)
  const stats=servers[1].drainCounters()
  assert.equal(stats.sponsored_reserved,2)
  assert.equal(stats.timing_sponsored_failed,1)
  assert.equal(Object.keys(stats).filter(k=>k.startsWith('timing_sponsored_ms_')).length,1)
  assert.equal(Object.keys(stats).some(k=>k.startsWith('timing_reply')),false)
  assert.equal(Object.values(stats).every(Number.isSafeInteger),true)
})
test('intro allowance spans replicas and preserves signed-in quota',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool=new pg.Pool({host:socket,database:'postgres',max:6,options:'-c search_path=practice_tests'})
  t.after(()=>pool.end())
  await pool.query('CREATE SCHEMA practice_tests')
  await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
  const key=randomBytes(32),limits={practice:13,global:15}
  const a=store(pool,key,limits),b=store(pool,key,limits)
  const id=randomUUID(), address='192.0.2.1'
  const proof=signCount=>({signCount,register:signCount===1,publicKey:'test',build:'272'})
  for(let n=1;n<12;n++)await a.reservePractice(id,address,proof(n))
  const attempts=await Promise.allSettled(Array.from({length:7},(_,i)=>(i%2?a:b).reservePractice(id,address,proof(i+12))))
  assert.equal(attempts.filter(x=>x.status==='fulfilled').length,1)
  await b.reservePractice(randomUUID(),address,proof(1))
  await assert.rejects(a.reservePractice(randomUUID(),address,proof(1)),/practice_limit/)
  assert.equal((await pool.query('select requests from daily_budget')).rows[0].requests,13)
  assert.equal((await pool.query('select * from usage')).rowCount,0)
  await pool.query("update practice_budget set expires=now()-interval '1 hour'")
  await a.clean()
  assert.equal((await pool.query('select * from practice_budget')).rowCount,0)
})
