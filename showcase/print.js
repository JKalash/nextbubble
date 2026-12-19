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

function renderPrintCode(container, seed) {
  if (!container || typeof document.createElementNS !== 'function') return
  const ns = 'http://www.w3.org/2000/svg'
  const dark = typeof window !== 'undefined' && window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches
  const ink = dark ? '#F6F2EA' : '#1B1A1F'
  const paper = dark ? '#1B1A1F' : '#F6F2EA'
  const ridge = dark ? '#5FC3A8' : '#0D6B58'
  const finder = dark ? '#E39A6E' : '#C96F43'
  const accent = dark ? '#0D6B58' : '#5FC3A8'
  let h = 2166136261 >>> 0
  for (let i = 0; i < seed.length; i++) h = Math.imul(h ^ seed.charCodeAt(i), 16777619) >>> 0
  const rnd = () => {
    h = (h + 0x6D2B79F5) >>> 0
    let t = Math.imul(h ^ (h >>> 15), 1 | h)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
  const el = (tag, attrs) => {
    const n = document.createElementNS(ns, tag)
    for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, String(v))
    return n
  }
  const svg = el('svg', { viewBox: '0 0 200 200', role: 'img', 'aria-label': 'Bubbleprint code' })
  const specs = [[93, 5.2, 40], [82, 5.2, 36], [71, 5.2, 32]]
  for (const [r, w, n] of specs) {
    const g = el('g', { fill: 'none', stroke: ink, 'stroke-width': w, 'stroke-linecap': 'round' })
    const step = 2 * Math.PI / n
    const bits = Array.from({ length: n }, () => rnd() < 0.55)
    bits[0] = false
    for (let i = 1; i < n;) {
      if (bits[i]) {
        let j = i
        while (j + 1 < n && bits[j + 1] && j - i < 3) j++
        const a0 = i * step + step * 0.22, a1 = (j + 1) * step - step * 0.22
        const x0 = 100 + r * Math.sin(a0), y0 = 100 - r * Math.cos(a0)
        const x1 = 100 + r * Math.sin(a1), y1 = 100 - r * Math.cos(a1)
        const large = a1 - a0 > Math.PI ? 1 : 0
        g.append(el('path', { d: `M${x0.toFixed(2)} ${y0.toFixed(2)}A${r} ${r} 0 ${large} 1 ${x1.toFixed(2)} ${y1.toFixed(2)}` }))
        i = j + 1
      } else i++
    }
    svg.append(g)
  }
  svg.append(el('circle', { cx: 100, cy: 7, r: 4.6, fill: finder }))
  const rg = el('g', { fill: 'none', stroke: ridge, 'stroke-width': 2.1, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' })
  const k = [5, 6, 7][Math.floor(rnd() * 3)], ph = rnd() * 6.28
  for (let li = 0; li < 6; li++) {
    const r0 = 57 - li * 5.3, amp = 0.9 + rnd() * 0.7, kk = k + (li % 2)
    const pts = []
    for (let t = 0; t <= 120; t++) {
      const th = t / 120 * 2 * Math.PI
      const rr = r0 + amp * Math.sin(kk * th + ph + li * 0.7) + 0.5 * Math.sin(3 * th + li)
      pts.push(`${(100 + rr * Math.sin(th)).toFixed(2)} ${(100 - rr * Math.cos(th)).toFixed(2)}`)
    }
    const cut = 8 + Math.floor(rnd() * 103), gap = 7
    const seq = pts.slice(cut + gap).concat(pts.slice(1, cut))
    rg.append(el('path', { d: 'M' + seq.join(' L') }))
  }
  svg.append(rg)
  svg.append(el('circle', { cx: 100, cy: 100, r: 21, fill: ink }))
  svg.append(el('rect', { x: 87, y: 88.5, width: 17, height: 12, rx: 6, fill: paper }))
  svg.append(el('rect', { x: 96, y: 99.5, width: 17, height: 12, rx: 6, fill: accent }))
  container.replaceChildren(svg)
}

function renderBubbleprint(profile, data) {
  const line = text => typeof text === 'string' && text.trim().length > 0
  function append(tag, text, parent=profile, cls) {
    const node = document.createElement(tag)
    if (cls) node.className = cls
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
  section('What it’s learned',data.traits,t=>t.statement)
  const quotes = Array.isArray(data.examples) ? data.examples.map(e=>e?.text).filter(line).slice(0,3) : []
  if (quotes.length) {
    const wrap = document.createElement('div')
    wrap.className = 'bubbles'
    for (const q of quotes) append('span', q, wrap, 'bubble')
    profile.append(wrap)
  }
  const pair=(a,b)=>line(a)&&line(b) ? a+' → '+b : null
  const word=w=>line(w?.text)&&line(w.use) ? w.text+' · '+w.use : w?.text
  section('Shorthand',data.lexicon?.substitutions,w=>pair(w?.from,w?.to))
  section('Phrases',data.lexicon?.phrases,word)
  section('Emoji',data.lexicon?.emoji,word)
  section('Usually avoided',data.lexicon?.avoid,w=>w?.text)
  section('Edits',data.corrections,c=>pair(c?.before,c?.after))
  if (!profile.childElementCount) append('p','There’s nothing to show in this copy.')
  profile.hidden=false
}

if (typeof window !== 'undefined') {
  const statusLine=document.getElementById('status')
  const profile=document.getElementById('profile')
  const seal=document.getElementById('seal')
  const titleEl=document.getElementById('title')
  const cta=document.getElementById('cta')
  const openApp=document.getElementById('open-app')
  renderPrintCode(seal, 'nextbubble-preview')
  const rawMatch=/^https:\/\/nextbubble\.app\/p\/([A-Za-z0-9_-]{22})#([A-Za-z0-9_-]{43})$/.exec(location.href)
  let appDeepLink=rawMatch ? ('nextbubble://p/' + rawMatch[1] + '#' + rawMatch[2]) : null
  let closed=false
  window.addEventListener('pagehide',()=>{
    closed=true
    appDeepLink=null
    profile.replaceChildren()
    if (cta) cta.hidden=true
    statusLine.textContent='Reopen the original link to view this copy.'
  })
  openBubbleprint(location.href,()=>history.replaceState(null,'',location.pathname),fetch)
    .then(data=>{
      if (closed) return
      const name=typeof data.name==='string' && data.name.trim().length>0 && data.name.trim().length<=40 ? data.name.trim() : null
      if (name && titleEl) {
        titleEl.textContent=name + '’s Bubbleprint'
        document.title=name + '’s Bubbleprint · NextBubble'
      }
      renderPrintCode(seal, data.id || 'nextbubble-preview')
      renderBubbleprint(profile,data)
      statusLine.textContent='Decrypted in your browser. Nothing was shared back.'
      if (cta) cta.hidden=false
      const isIOS=/iPhone|iPad|iPod/i.test(navigator.userAgent || '')
      if (openApp && appDeepLink && isIOS) {
        openApp.textContent=name ? ('Try texting as ' + name + ' in NextBubble') : 'Open in NextBubble'
        openApp.hidden=false
        openApp.addEventListener('click',()=>{
          if (appDeepLink) location.href=appDeepLink
        })
      }
    })
    .catch(error=>{
      if (closed) return
      appDeepLink=null
      profile.replaceChildren()
      if (cta) cta.hidden=false
      statusLine.textContent=error.message==='expired' ? 'This link has expired or been revoked.' :
        'Couldn’t open this copy. Reopen the complete original link in an up-to-date browser.'
    })
}
