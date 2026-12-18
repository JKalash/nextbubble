'use strict'

// No third-party scripts, analytics, clipboard, saved plaintext or automatic import.
async function openBubbleprint(url, removeFragment, fetchCiphertext) {
  const match = /^https:\/\/nextbubble\.app\/p\/([A-Za-z0-9_-]{22})#([A-Za-z0-9_-]{43})$/.exec(url)
  removeFragment()
  if (!match) throw Error('invalid')
  const [, id, secret] = match
  function bytes(value) {
    if (typeof value !== 'string' || value.length > 349526 || !/^[A-Za-z0-9_-]+$/.test(value)) throw Error('invalid')
    const raw = atob(value.replaceAll('-', '+').replaceAll('_', '/'))
    if (btoa(raw).replaceAll('+','-').replaceAll('/','_').replaceAll('=','') !== value) throw Error('invalid')
    return Uint8Array.from(raw, c => c.charCodeAt(0))
  }

  const key = await crypto.subtle.importKey('raw', bytes(secret), 'AES-GCM', false, ['decrypt'])
  const response = await fetchCiphertext('https://nextbubble-api.onrender.com/v1/bubbleprints/' + id, {
    credentials:'omit', redirect:'error', referrerPolicy:'no-referrer', cache:'no-store',
    signal: AbortSignal.timeout(20000)
  })
  if (!response.ok) throw Error(response.status === 404 ? 'expired' : 'offline')
  const envelope = bytes((await response.json()).ciphertext)
  if (envelope.length < 29 || envelope.length > 262144) throw Error('invalid')
  const raw = await crypto.subtle.decrypt({name:'AES-GCM', iv:envelope.subarray(0,12)}, key, envelope.subarray(12))
  let count = 0
  const capped = new TransformStream({
    transform(chunk, controller) {
      count += chunk.byteLength
      if (count > 8388608) throw Error('invalid')
      controller.enqueue(chunk)
    }
  })
  const stream = new Blob([raw]).stream().pipeThrough(new DecompressionStream('deflate-raw')).pipeThrough(capped)
  const data = JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(await new Response(stream).arrayBuffer()))
  if (data?.format !== 'bubbleprint' || data.version !== 1 || typeof data.id !== 'string' ||
      !Array.isArray(data.traits) || !data.traits.every(t=>typeof t?.statement==='string')) throw Error('invalid')
  return data
}

function renderBubbleprint(profile, data) {
  const line = text => typeof text === 'string' && text.trim().length > 0
  function append(tag, text, parent=profile) {
    const node = document.createElement(tag)
    node.textContent = text
    node.dir = 'auto'
    parent.append(node)
  }
  function section(title, rows, label) {
    if (!Array.isArray(rows)) return
    const list = document.createElement('ul')
    for (const row of rows) {
      const value = label(row)
      if (line(value)) append('li',value,list)
    }
    if (list.childElementCount) {
      append('h2',title)
      profile.append(list)
    }
  }
  if (line(data.signature)) append('p',data.signature)
  section('How they text',data.traits,t=>t.statement)
  const pair=(a,b)=>line(a)&&line(b) ? a+' → '+b : null
  const word=w=>line(w?.text)&&line(w.use) ? w.text+' · '+w.use : w?.text
  section('Shorthand',data.lexicon?.substitutions,w=>pair(w?.from,w?.to))
  section('Phrases',data.lexicon?.phrases,word)
  section('Emoji',data.lexicon?.emoji,word)
  section('Usually avoided',data.lexicon?.avoid,w=>w?.text)
  section('Edits',data.corrections,c=>pair(c?.before,c?.after))
  section('Examples',data.examples,e=>e?.text)
  if (!profile.childElementCount) append('p','There’s nothing to show in this copy.')
  profile.hidden=false
}

if (typeof window !== 'undefined') {
  const statusLine=document.getElementById('status')
  const profile=document.getElementById('profile')
  let closed=false
  window.addEventListener('pagehide',()=>{
    closed=true
    profile.replaceChildren()
    statusLine.textContent='Reopen the original link to view this copy.'
  })
  openBubbleprint(location.href,()=>history.replaceState(null,'',location.pathname),fetch)
    .then(data=>{
      if (closed) return
      renderBubbleprint(profile,data)
      statusLine.textContent='Decrypted in this browser. Nothing was added to your keyboard.'
    })
    .catch(error=>{
      if (closed) return
      profile.replaceChildren()
      statusLine.textContent=error.message==='expired' ? 'This link has expired or been revoked.' :
        'Couldn’t open this copy. Reopen the complete original link in an up-to-date browser.'
    })
}
