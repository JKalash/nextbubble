import assert from 'node:assert/strict'
import {test} from 'node:test'
import {readFile} from 'node:fs/promises'
import {runInNewContext} from 'node:vm'
import {createCipheriv,randomBytes} from 'node:crypto'
import {deflateRawSync} from 'node:zlib'

const source=await readFile(new URL('../showcase/print.js',import.meta.url),'utf8')
function reader(document) {
  return runInNewContext(source+'\n;({openBubbleprint,renderBubbleprint})',{
    document,crypto,Response,Blob,TextDecoder,TransformStream,DecompressionStream,atob,btoa,AbortSignal
  })
}
const original={format:'bubbleprint',version:1,id:'fictional',signature:'<script>unsafe()</script>',
  traits:[{statement:'You soften requests',evidence:['private']}]}
function envelope(data) {
  // Apple Compression uses raw DEFLATE, CryptoKit sealedBox.combined places
  // the 12-byte IV before the ciphertext and the 16-byte tag after it.
  const key=randomBytes(32)
  const iv=randomBytes(12)
  const cipher=createCipheriv('aes-256-gcm',key,iv)
  const encrypted=cipher.update(deflateRawSync(JSON.stringify(data)))
  const bytes=Buffer.concat([iv,encrypted,cipher.final(),cipher.getAuthTag()])
  const id=randomBytes(16).toString('base64url')
  return {url:'https://nextbubble.app/p/'+id+'#'+key.toString('base64url'),id,bytes}
}

test('link reader strips the fragment before fetching and renders text only',async()=>{
  class Element {
    children=[]
    get childElementCount(){return this.children.length}
    append(child){this.children.push(child)}
    set innerHTML(_){assert.fail('never render HTML')}
  }
  const {openBubbleprint,renderBubbleprint}=reader({createElement:()=>new Element()})
  const {url,id,bytes}=envelope(original)
  let removed=false
  const data=await openBubbleprint(url,()=>{removed=true},async(target,options)=>{
    assert.ok(removed)
    assert.equal(target,'https://nextbubble-api.onrender.com/v1/bubbleprints/'+id)
    assert.equal(options.credentials,'omit')
    assert.equal(options.redirect,'error')
    assert.equal(options.cache,'no-store')
    assert.equal(options.referrerPolicy,'no-referrer')
    assert.ok(!JSON.stringify(options).includes(url.split('#')[1]))
    return Response.json({ciphertext:bytes.toString('base64url')})
  })
  const profile=new Element()
  renderBubbleprint(profile,data)
  assert.equal(profile.children[0].textContent,original.signature)
  assert.equal(profile.children[2].children[0].textContent,original.traits[0].statement)
  assert.doesNotMatch(JSON.stringify(profile),/private/)
})

test('links reject foreign hosts, query strings, tampering, unsupported versions and excessive inflation',async()=>{
  const {openBubbleprint}=reader()
  const {url,bytes}=envelope(original)
  let calls=0
  for(const bad of [url.replace('nextbubble.app','nextbubble.app.example'),url.replace('#','?k='),url+'=']){
    await assert.rejects(openBubbleprint(bad,()=>{},()=>{calls++}))
  }
  assert.equal(calls,0)
  const read=({url,bytes})=>openBubbleprint(url,()=>{},()=>Response.json({ciphertext:bytes.toString('base64url')}))
  bytes[bytes.length-1]^=1
  await assert.rejects(read({url,bytes}))
  await assert.rejects(read(envelope({...original,version:2})))
  await assert.rejects(read(envelope({...original,excess:'x'.repeat(8388608)})))
  await assert.rejects(openBubbleprint(url,()=>{},()=>new Response(null,{status:404})),/expired/)
})
