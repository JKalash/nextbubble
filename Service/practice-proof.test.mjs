import { test } from 'node:test'
import assert from 'node:assert/strict'
import { createHash, generateKeyPairSync, randomBytes, sign } from 'node:crypto'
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

function signed(nonce,seq,metadata,bundle=app) {
  const count=Buffer.alloc(4)
  count.writeUInt32BE(seq)
  const authenticatorData=Buffer.concat([hash(bundle),Buffer.from([1]),count,metadata?encode(metadata):Buffer.alloc(0)])
  const client=Buffer.concat([Buffer.from('NextBubble.practice.v1\n'+nonce+'\n'),payload])
  const signature=sign('sha256',hash(Buffer.concat([authenticatorData,hash(client)])),keys.privateKey)
  return {keyId,challenge:nonce,payload:base64(payload),assertion:base64(encode({authenticatorData:new Uint8Array(authenticatorData),signature:new Uint8Array(signature)}))}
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
  const updated=practiceVerifier({...config,PRACTICE_BUILDS:'273'})
  const verified=updated(practiceEnvelope(signed(challenge(),4,ext)),registration)
  assert.equal(verified.signCount,4)
  assert.equal(verified.build,'273')
  assert.throws(()=>updated(practiceEnvelope(signed(challenge(),5)),registration),/practice_proof/)
  for(const invalid of [{...ext,apple_bundle_version_01:'999'}, {...ext,apple_validation_category_01:Uint8Array.from([3,0,0,0])}])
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
