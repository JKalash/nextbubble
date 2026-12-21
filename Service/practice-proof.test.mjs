import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHash, generateKeyPairSync, randomBytes, randomUUID, sign } from 'node:crypto'
import { once } from 'node:events'
import { readFile } from 'node:fs/promises'
import { encode } from 'cbor2'
import pg from 'pg'
import { practiceVerifier, practiceEnvelope } from './practice-proof.mjs'
import { api } from './http.mjs'
import { store } from './store.mjs'

const config={APPLE_TEAM_ID:'A123456789',APPLE_BUNDLE_ID:'org.example.synthetic',PRACTICE_BUILDS:'272,273'}
const verify=practiceVerifier(config)
const hash=data=>createHash('sha256').update(data).digest()
const base64=data=>Buffer.from(data).toString('base64')
const challenge=()=>randomBytes(32).toString('base64url')
const payload=Buffer.from(JSON.stringify({kind:'reply',practice:'partner',scene:'una película 🍿',primary:'en',language:'es',draft:'',history:[]}))
const keys=generateKeyPairSync('ec',{namedCurve:'prime256v1'})
const keyId=base64(hash(keys.publicKey.export({type:'spki',format:'der'}).subarray(-65)))
const registration={publicKey:keys.publicKey.export({type:'spki',format:'pem'}),signCount:1,build:'272'}
const app=config.APPLE_TEAM_ID+'.'+config.APPLE_BUNDLE_ID

function signed(nonce,seq,metadata,bundle=app,bytes=payload) {
  const count=Buffer.alloc(4)
  count.writeUInt32BE(seq)
  const authenticatorData=Buffer.concat([hash(bundle),Buffer.from([1]),count,metadata?encode(metadata):Buffer.alloc(0)])
  const client=Buffer.concat([Buffer.from('NextBubble.practice.v1\n'+nonce+'\n'),bytes])
  const signature=sign('sha256',hash(Buffer.concat([authenticatorData,hash(client)])),keys.privateKey)
  return {keyId,challenge:nonce,payload:base64(bytes),assertion:base64(encode({authenticatorData:new Uint8Array(authenticatorData),signature:new Uint8Array(signature)}))}
}

test('proof binds exact bytes, fresh challenge, app, signature, approved build and strictly increasing counter',()=>{
  const valid=signed(challenge(),2)
  const result=verify(practiceEnvelope(valid),registration)
  assert.deepEqual(result,{...registration,register:false,signCount:2})
  assert.throws(()=>practiceVerifier({...config,PRACTICE_BUILDS:''}))
  assert.throws(()=>practiceVerifier({...config,PRACTICE_BUILDS:'*'}))
  assert.throws(()=>verify(practiceEnvelope(valid),{...registration,build:'271'}),/practice_proof/)
  assert.throws(()=>verify(practiceEnvelope(valid),undefined),/practice_proof/)
  assert.throws(()=>verify(practiceEnvelope({...valid,attestation:base64(encode({}))}),undefined),/practice_proof/)
  for(const sample of [
    {...valid,payload:base64(Buffer.concat([payload,Buffer.from(' ')]))},
    {...valid,challenge:challenge()}, {...valid,assertion:base64(randomBytes(23))},
    {...valid,attestation:'AA=='},signed(challenge(),1),signed(challenge(),0),
    signed(challenge(),3,null,'org.example.unrelated')
  ]) assert.throws(()=>verify(practiceEnvelope(sample),registration),/practice_proof/)
  for(const sample of [{...valid,actor:'spoof'}, {...valid,keyId:'xx'}, {...valid,payload:'='}, {...valid,payload:base64('null')}])
    assert.throws(()=>practiceEnvelope(sample),/invalid_input/)
  const ext={apple_bundle_version_01:'273',apple_validation_category_01:Uint8Array.from([2,0,0,0])}
  const appStoreExt={apple_bundle_version_01:'273',apple_validation_category_01:Uint8Array.from([4,0,0,0])}
  const updated=practiceVerifier({...config,PRACTICE_BUILDS:'273'})
  const verified=updated(practiceEnvelope(signed(challenge(),4,ext)),registration)
  assert.equal(verified.signCount,4)
  assert.equal(verified.build,'273')
  const appStoreVerified=updated(practiceEnvelope(signed(challenge(),5,appStoreExt)),registration)
  assert.equal(appStoreVerified.signCount,5)
  assert.equal(appStoreVerified.build,'273')
  assert.throws(()=>updated(practiceEnvelope(signed(challenge(),6)),registration),/practice_proof/)
  for(const invalid of [
    {...ext,apple_bundle_version_01:'999'},
    {...ext,apple_validation_category_01:Uint8Array.from([1,0,0,0])},
    {...ext,apple_validation_category_01:Uint8Array.from([3,0,0,0])},
    {...ext,apple_validation_category_01:Uint8Array.from([5,0,0,0])}
  ])
    assert.throws(()=>verify(practiceEnvelope(signed(challenge(),4,invalid)),registration),/practice_proof/)
})

const socket=process.env.NB_TEST_SOCKET
test('two replicas share the challenge and assertion barrier before charging or generating',{skip:!socket},async t=>{
  assert.match(socket,/^\/tmp\/nextbubble-check\.[a-zA-Z0-9]+$/)
  const pool=new pg.Pool({host:socket,database:'postgres',max:8,options:'-c search_path=practice_proof'})
  const servers=[]
  t.after(async()=>{ await Promise.all(servers.map(s=>s.shutdown())); await pool.end() })
  await pool.query('CREATE SCHEMA practice_proof')
  await pool.query(await readFile(new URL('schema.sql',import.meta.url),'utf8'))
  const master=randomBytes(32),limits={practice:20,global:40}
  let generated=0
  async function endpoint(){
    const db=store(pool,master,limits)
    const s=api({db,verifyPractice:verify,generate:async body=>{
      generated++
      assert.ok(!JSON.stringify(body).includes(keyId))
      return Response.json({choices:[{finish_reason:'stop',message:{content:JSON.stringify({text1:'vienes?',meaning1:'coming?'})}}]})
    }})
    servers.push(s)
    s.listen(0,'127.0.0.1')
    await once(s,'listening')
    return (args,route='')=>fetch('http://127.0.0.1:'+s.address().port+'/v1/practice'+route,{
      method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(args)})
  }
  const db=store(pool,master,limits)
  const a=await endpoint(),b=await endpoint()
  const issue=async()=>await (await a({keyId},'/challenge')).json()
  const first=await issue()
  assert.equal(first.registered,false)
  assert.equal((await b(signed(first.challenge,1))).status,403)
  // Seed the post-attestation state only. The HTTP paths below use real
  // signatures and PostgreSQL. No Apple signing credentials in this test.
  await db.reservePractice(keyId,'192.0.2.1',{...registration,register:true})
  const fresh=await issue()
  assert.equal(fresh.registered,true)
  const request=signed(fresh.challenge,2)
  const swapped={...request,keyId:base64(randomBytes(32))}
  assert.equal((await b(swapped)).status,409)
  const raced=await Promise.all([a(request),b(request)])
  assert.deepEqual(raced.map(r=>r.status).sort(),[200,409])
  const retry=await issue()
  assert.equal((await a(signed(retry.challenge,2))).status,403)
  assert.equal((await b(signed(retry.challenge,3))).status,409)
  const left=await issue(),right=await issue()
  const both=await Promise.all([a(signed(left.challenge,3)),b(signed(right.challenge,3))])
  assert.deepEqual(both.map(r=>r.status).sort(),[200,403])
  const expired=await issue()
  await pool.query("UPDATE practice_challenges SET expires=now()-interval '1 second'")
  assert.equal((await b(signed(expired.challenge,4))).status,409)
  const update=await issue()
  const metadata={apple_bundle_version_01:'273',apple_validation_category_01:Uint8Array.from([2,0,0,0])}
  assert.equal((await b(signed(update.challenge,4,metadata))).status,200)
  assert.deepEqual((await pool.query('SELECT build,sign_count::int FROM practice_keys')).rows,[{build:'273',sign_count:4}])
  assert.equal(generated,3)
  assert.equal((await pool.query('SELECT requests FROM daily_budget')).rows[0].requests,4)
  const observed=servers.map(s=>s.drainCounters())
  assert.equal(observed.reduce((n,r)=>n+(r.sponsored_reserved??0),0),3)
  assert.equal(observed.reduce((n,r)=>n+(r.sponsored_unverified??0),0),7)
  assert.equal((await pool.query('SELECT count(*)::int AS n FROM usage')).rows[0].n,0)
  await pool.query("UPDATE practice_keys SET expires=now()-interval '1 second'")
  await store(pool,master,{}).clean()
  for(const table of ['practice_challenges','practice_keys'])assert.equal((await pool.query('select * from '+table)).rowCount,0)
})

test('release preflight is build-specific, never implies authorization and rejects ambiguous probes',async t=>{
  for (const verifyPractice of [undefined, verify]) {
    const s=api({verifyPractice})
    t.after(()=>s.shutdown())
    s.listen(0,'127.0.0.1')
    await once(s,'listening')
    const url='http://127.0.0.1:'+s.address().port+'/v1/capabilities'
    for (const build of ['272','273','274','1272']) {
      const probe=await fetch(url+'?build='+build)
      assert.equal(probe.status,200)
      assert.equal(probe.headers.get('cache-control'),'no-store')
      assert.deepEqual(await probe.json(),{voiceStudy:1,sponsoredPractice:!!verifyPractice && ['272','273'].includes(build)})
    }
    for (const query of ['','?build=','?build=0272','?build=0','?build=1000000000','?build=272&build=273','?build=272&other=1']) {
      assert.equal((await fetch(url+query)).status,400)
    }
  }
})

// Sign the exact sponsored payload and exercise the real HTTP validators on
// both routes. A service accepting ordinary replies alone is insufficient.
test('a compatible service accepts the app’s anonymous sketch and signed-in review formats',async t=>{
  const sample={primary:'en',language:'en',voiceStudy:['hold on haha','nah sorry','lemme check']}
  const sketch={...sample,kind:'reply',practice:'bubbleprint'}
  const review={...sample,kind:'guidance',existing:[],forgotten:[],corrections:[]}
  const reservations=[]
  const s=api({verifyPractice:verify,identity:{},db:{
    async consumePracticeChallenge(){return registration},
    async reservePractice(){reservations.push('practice')},
    async account(){return {id:'sample'}},
    async reserve(token,request,kind){reservations.push(kind); return {remaining:{reply:2}}},
    async complete(){}
  },generate:async body=>{
    assert.equal(body.response_format.json_schema.name,'writing_moves')
    assert.equal(body.store,false)
    const content=JSON.stringify({moves:[{topic:'shorten',pattern:'You compress phrases.',evidence:'lemme'}],
      signature:'Short and sweet',plain:'Let me go',styled:'lemme go'})
    return Response.json({choices:[{finish_reason:'stop',message:{content}}]})
  }})
  t.after(()=>s.shutdown())
  s.listen(0,'127.0.0.1')
  await once(s,'listening')
  const url='http://127.0.0.1:'+s.address().port+'/v1/'
  const post=(route,body,headers={})=>fetch(url+route,{method:'POST',
    headers:{'content-type':'application/json',...headers},body:JSON.stringify(body)})
  assert.deepEqual(await (await fetch(url+'capabilities?build=272')).json(),{voiceStudy:1,sponsoredPractice:true})
  const request=signed(challenge(),2,null,app,Buffer.from(JSON.stringify(sketch)))
  assert.equal((await post('practice',{...request,challenge:challenge()})).status,403)
  assert.equal((await post('assist',review)).status,401)
  assert.deepEqual(reservations,[])
  const sponsored=await post('practice',request)
  const account=await post('assist',review,{authorization:'Bearer '+challenge(),'idempotency-key':randomUUID()})
  for (const response of [sponsored,account]) {
    assert.equal(response.status,200)
    const report=JSON.parse((await response.json()).choices[0].message.content)
    assert.equal(report.moves[0].evidence,'lemme')
  }
  assert.deepEqual(reservations,['practice','guidance'])
})

test('a minimum build admits every later TestFlight build without a list edit',()=>{
  const open=practiceVerifier({...config,PRACTICE_BUILDS:'273+'})
  assert.equal(open.allowsBuild('273'),true)
  assert.equal(open.allowsBuild('9000'),true)
  for(const build of ['272','0273','27a','',undefined,'273+']) assert.equal(open.allowsBuild(build),false)
  const valid=signed(challenge(),2)
  assert.equal(open(practiceEnvelope(valid),{...registration,build:'274'}).build,'274')
  assert.throws(()=>open(practiceEnvelope(signed(challenge(),3)),{...registration,build:'272'}),/practice_proof/)
  for(const bad of ['0+','+','273++','273+,274']) assert.throws(()=>practiceVerifier({...config,PRACTICE_BUILDS:bad}))
})
