import { createHmac, randomBytes } from 'node:crypto'
import { isIP, isIPv4 } from 'node:net'
import { createServer } from 'node:http'
import { challengeKey, practiceEnvelope } from './practice-proof.mjs'
import { completion, Failure, forward, requireInput } from './ai.mjs'
import { timingBounds } from './config.mjs'

const reviewLimit = 2 * 1024 * 1024
async function read(req,limit=160000) {
  requireInput(req.headers['content-type']?.split(';')[0] === 'application/json')
  let size = 0
  const chunks = []
  for await (const chunk of req) {
    size += chunk.length
    if (size > limit) throw new Failure(413,'too_large')
    chunks.push(chunk)
  }
  let body
  try {
    const text = new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size))
    body = JSON.parse(text)
  } catch { throw new Failure(400,'invalid_json') }
  requireInput(body && typeof body === 'object' && !Array.isArray(body))
  if (limit===reviewLimit && size>160000 && !(body.kind==='guidance' && Array.isArray(body.voiceStudy))) throw new Failure(413,'too_large')
  return body
}

function sealedExport(body) {
  requireInput(Object.keys(body).every(key=>key==='ciphertext'||key==='days'))
  const {ciphertext,days=7}=body
  requireInput(Number.isInteger(days)&&days>=1&&days<=30&&typeof ciphertext==='string'&&
    /^[A-Za-z0-9_-]+$/.test(ciphertext))
  const bytes=Buffer.from(ciphertext,'base64url')
  requireInput(bytes.length>=29&&bytes.length<=262144&&bytes.toString('base64url')===ciphertext)
  return {bytes,days}
}

function json(res, value, status=200) {
  res.writeHead(status,{'content-type':'application/json'})
  res.end(JSON.stringify(value))
}

// Separate tables prevent a busy login path from locking out account operations.
// At capacity keep existing limits and share a bounded set of counters among
// new arrivals. Evicting live entries would reset their limits prematurely.
export function minuteLimit(limit) {
  const secret = randomBytes(32)
  const exact = new Map()
  const extra = new Uint16Array(1024)
  let period
  return (key,now=Date.now()) => {
    const minute = Math.floor(now/60000)
    if (minute !== period) {
      exact.clear()
      extra.fill(0)
      period = minute
    }
    const hash = createHmac('sha256',secret).update(key).digest()
    const id = hash.toString('hex',0,16)
    const count = exact.get(id)
    if (count === undefined && exact.size >= 20000) {
      const bucket = hash.readUInt16BE() % extra.length
      if (extra[bucket] >= limit) throw new Failure(429,'slow_down')
      extra[bucket]++
    } else {
      if (count >= limit) throw new Failure(429,'slow_down')
      exact.set(id,(count ?? 0)+1)
    }
  }
}

function source(req,privateALB,trustRenderProxy=false) {
  if (privateALB) {
    // Only the isolated IPv4 ALB may connect to the task. Its append mode
    // puts the observed address last, after any client-supplied values.
    const address = req.headers['x-forwarded-for']?.split(',').at(-1).trim()
    requireInput(typeof address === 'string' && isIPv4(address))
    return address
  }
  if (trustRenderProxy) {
    // Render sits behind Cloudflare, which always overwrites CF-Connecting-IP with the
    // real client address. True-Client-IP is only set on some plans, so a caller
    // could supply it. Never prefer it to CF-Connecting-IP.
    const candidate = req.headers['cf-connecting-ip'] ?? req.headers['true-client-ip']
    if (typeof candidate === 'string') {
      const address = candidate.trim()
      if (isIP(address) !== 0) return address
    }
  }
  return req.socket.remoteAddress
}

export function api({db, identity, generate, productID, plus, concurrency=64, privateALB=false, trustRenderProxy=false, verifyPractice, revenueCat}) {
  if (revenueCat && (privateALB || productID)) throw Error('Conflicting billing modes')
  let active = 0, peak = 0
  let routes = 0, drained, shutdown
  // A full inference window must not prevent an account from being closed
  // before delivery. Only these exact operations get one extra slot each.
  const priority = new Set(['POST /v1/logout','DELETE /v1/account','POST /v1/apple-events'])
  const overflow = new Set()
  let readiness
  const practiceLimit = minuteLimit(36)
  const loginCap = 300
  const loginLimit = minuteLimit(loginCap)
  const notificationLimit = minuteLimit(300)
  const accountLimit = minuteLimit(90)
  const purchaseLimit = minuteLimit(8)
  const createLimit = minuteLimit(6)
  const downloadLimit = minuteLimit(300)
  const linkLimit = minuteLimit(60)
  const refreshing = new Map()
  const retryAfter = new Map()
  const billingTasks = new Set()
  function trackBilling(task) {
    const tracked=task.catch(()=>count('subscription_refresh_failed'))
      .finally(()=>billingTasks.delete(tracked))
    billingTasks.add(tracked)
  }
  let outcomes = {}
  function count(event) { outcomes[event] = (outcomes[event] ?? 0) + 1 }
  function measure(res,operation,start) {
    let first
    function timing(key,ms) {
      const bound = timingBounds.find(limit=>ms<=limit) ?? 'over'
      count('timing_'+key+'_ms_'+bound)
    }
    res.once('finish',()=>{
      if (res.statusCode !== 200) return count('timing_'+operation+'_failed')
      timing(operation,performance.now()-start)
      if (first !== undefined) timing(operation+'_first',first)
    })
    res.once('close',()=>{
      if (!res.writableFinished) count('timing_'+operation+'_failed')
    })
    return ()=>{ first ??= performance.now()-start }
  }
  let nextPrune = 0
  async function status(token) {
    const {burst, ...info} = await db.status(token)
    return {...info, productID, plus}
  }
  async function recheckPurchase(user,freshLogin=false) {
    if (!productID || !user.original_id) return
    const now = Date.now()
    if (now >= nextPrune) {
      for (const [id,until] of retryAfter) if (until <= now) retryAfter.delete(id)
      nextPrune = now+60000
    }
    const checked = user.checked_at?.getTime()
    const end = user.paid_until?.getTime() ?? 0
    // Recheck at the first request past the signed end, even after a long
    // absence. A billing retry or quarantined restore can also become active.
    const crossedExpiry = checked < end && end <= now
    const interval = (end > now ? 6 : 1)*3600000
    if (checked != null && !crossedExpiry && now-checked < interval) return
    const key = user.incarnation+':'+user.original_id
    if (!freshLogin && retryAfter.get(key) > now) return
    if (!refreshing.has(key)) {
      const update = db.beginSubscriptionCheck(user)
        .then(async check=>{
          const result = await identity.refreshSubscription({originalID:user.original_id,accountID:user.id})
          await db.subscription(user,result,check,{refresh:true})
        })
        .then(()=>retryAfter.delete(key))
        .catch(()=>{
          // Never advance checked_at on failure. Cached time still expires.
          retryAfter.set(key,Date.now()+60000)
          count('subscription_refresh_failed')
        })
        .finally(()=>refreshing.delete(key))
      refreshing.set(key,update)
    }
    await refreshing.get(key)
  }
  async function restorePurchase(user,transaction) {
    // At most one extra verification if a different, inactive purchase won a race.
    for (let n=0;n<2;n++) {
      const check = await db.beginSubscriptionCheck(user)
      const result = await identity.subscription({transaction,accountID:user.id})
        .catch(error=>{
          if (error?.retryable === true) throw new Failure(503,'temporarily_unavailable')
          throw new Failure(422,'verify_purchase')
        })
      if (await db.subscription(user,result,check) !== 'recheck') return
    }
    throw new Failure(503,'temporarily_unavailable')
  }
  function identityFailure(code) {
    return error => {
      if (error?.retryable === true) throw new Failure(503,'temporarily_unavailable')
      throw new Failure(401,code)
    }
  }
  async function route(req,res,start) {
    const path = req.method+' '+req.url
    if (path === 'GET /ready') {
      // Concurrent probes share one database round trip under pressure.
      readiness ??= db.ready().finally(()=>{readiness = undefined})
      await readiness
      return json(res,{ok:true})
    }
    // Render sets RENDER_GIT_COMMIT on deploy. Releases compare it with the
    // build's commit so an app never ships against an older server.
    if (path === 'GET /health') return json(res,{ok:true, commit:/^[a-f0-9]{40}$/.test(process.env.RENDER_GIT_COMMIT??'') ? process.env.RENDER_GIT_COMMIT : null})
    // Public archive preflight. Expose neither the list of builds nor
    // account state. A positive response is not a reservation or grant.
    if (path === 'GET /v1/capabilities' || path.startsWith('GET /v1/capabilities?')) {
      const build = /^GET \/v1\/capabilities\?build=([1-9]\d{0,8})$/.exec(path)?.[1]
      requireInput(build)
      return json(res,{voiceStudy:1, sponsoredPractice:verifyPractice?.allowsBuild?.(build) === true,
        ...(revenueCat?.mode && {billing:revenueCat.mode})})
    }
    if(path==='POST /v1/practice/challenge' || path==='POST /v1/practice'){
      if(!verifyPractice)throw new Failure(404,'practice_unavailable')
      const address=source(req,privateALB,trustRenderProxy)
      practiceLimit(address)
      if(path==='POST /v1/practice/challenge'){
        const id=challengeKey(await read(req))
        await db.admitLogin('practice/'+address,18)
        return json(res,await db.practiceChallenge(id))
      }
      const envelope=practiceEnvelope(await read(req))
      const {keyId,challenge,input,body}=envelope
      const registration=await db.consumePracticeChallenge(keyId,challenge)
      const proof=verifyPractice(envelope,registration)
      const cancel=new AbortController()
      res.on('close',()=>cancel.abort())
      const signal=AbortSignal.any([cancel.signal,AbortSignal.timeout(35000)])
      if(res.destroyed)return
      await db.reservePractice(keyId,address,proof)
      // Count the committed attempt even if the client disconnected or
      // generation fails. Never emit a key, challenge, scene or user choice.
      count('sponsored_reserved')
      measure(res,'sponsored',start)
      signal.throwIfAborted()
      await forward(await generate(body,signal),res,input,signal,async()=>signal.throwIfAborted())
      return
    }
    if (path === 'POST /v1/revenuecat-events') {
      if (!revenueCat) throw new Failure(404,'unknown_route')
      revenueCat.authenticate(req.headers.authorization)
      notificationLimit(source(req,privateALB,trustRenderProxy))
      await revenueCat.event(await read(req))
      return json(res,{ok:true})
    }
    if (path === 'POST /v1/apple-events') {
      notificationLimit(source(req,privateALB,trustRenderProxy))
      const {payload} = await read(req)
      requireInput(typeof payload === 'string' && payload.length < 64000)
      const event = await identity.verifyNotification({payload}).catch(identityFailure('invalid_notification'))
      if (event) await db.revoked(event)
      return json(res,{ok:true})
    }
    if (path === 'POST /v1/challenge' || path === 'POST /v1/sign-in') {
      const peer = source(req,privateALB,trustRenderProxy)
      loginLimit(peer)
      // During a rolling update the new task has an empty local table.
      // Charge the shared budget before issuing or consuming a challenge.
      await db.admitLogin(peer,loginCap)
      if (path.endsWith('challenge')) return json(res,{nonce:await db.challenge()})
      const {code,nonce} = await read(req)
      requireInput(typeof code === 'string' && code.length>0 && code.length<=4096 &&
        typeof nonce === 'string' && /^[a-zA-Z0-9_-]{43}$/.test(nonce))
      await db.consume(nonce)
      const user = await identity.signIn({code,nonce}).catch(identityFailure('apple_sign_in'))
      const token = await db.signIn(user)
      if (productID) await recheckPurchase(await db.account(token,identity.refreshIdentity),true)
      return json(res,{token, account:await status(token)})
    }
    const linkID = /^\/v1\/bubbleprints\/([A-Za-z0-9_-]{22})$/.exec(req.url)?.[1]
    if (linkID && req.method==='GET') {
      res.setHeader('access-control-allow-origin','https://nextbubble.app')
      res.setHeader('x-content-type-options','nosniff')
      downloadLimit(source(req,privateALB,trustRenderProxy))
      linkLimit(linkID)
      return json(res,{ciphertext:await db.fetchLink(linkID)})
    }
    const token = /^Bearer ([a-zA-Z0-9_-]{43})$/.exec(req.headers.authorization)?.[1]
    if (!token) throw new Failure(401,'sign_in')
    if (path === 'POST /v1/logout') {
      await db.logout(token)
      return json(res,{ok:true})
    }
    if (path === 'DELETE /v1/account') {
      // Deletion requires a valid local session under lock, even if a daily
      // grant check is overdue. An Apple outage must not delay local erasure.
      const complete = await db.remove(token,identity.revoke,()=>json(res,{ok:true}))
      if (!complete) count('apple_revocation_deferred')
      return
    }
    // Revocation remains available if an Apple verification is overdue.
    // The store rechecks the unexpired session under an account lock.
    if (req.method==='DELETE' && (req.url==='/v1/bubbleprints'||linkID)) {
      await db.revokeLinks(token,linkID)
      return json(res,{ok:true})
    }
    const user = await db.account(token,identity.refreshIdentity)
    accountLimit(user.id)
    if (path==='GET /v1/bubbleprints') return json(res,{links:await db.listLinks(token)})
    if (path==='POST /v1/bubbleprints') {
      createLimit(user.id)
      const {bytes,days}=sealedExport(await read(req,352000))
      return json(res,await db.createLink(token,bytes,days))
    }
    if (path === 'POST /v1/subscription') {
      if (!productID) throw new Failure(403,'store_closed')
      purchaseLimit(user.id)
      const {transaction} = await read(req)
      requireInput(typeof transaction === 'string' && transaction.length>0 && transaction.length<64000)
      await restorePurchase(user,transaction)
      return json(res,await status(token))
    }
    if (path === 'POST /v1/billing/connect') {
      if (!revenueCat) throw new Failure(403,'store_closed')
      requireInput(Object.keys(await read(req)).length===0)
      return json(res,{...await revenueCat.connect(user.incarnation),plus})
    }
    if (path === 'POST /v1/billing/refresh') {
      if (!revenueCat) throw new Failure(403,'store_closed')
      purchaseLimit(user.id)
      requireInput(Object.keys(await read(req)).length===0)
      await revenueCat.refresh(user.incarnation,true)
      return json(res,await status(token))
    }
    if (revenueCat && path==='GET /v1/account') {
      // A current grant already carries its original verification deadline.
      // Let Account load while a discretionary check runs, as for /assist.
      // Free accounts without a pending purchase need no provider work.
      const current = await status(token)
      if (!current.billingVerificationPending) {
        if (current.paid) trackBilling(revenueCat.refresh(user.incarnation))
        return json(res,current)
      }
      // Never show a stale grant while waiting for renewal or verification.
      await revenueCat.refresh(user.incarnation).catch(()=>count('subscription_refresh_failed'))
      return json(res,await status(token))
    }
    await recheckPurchase(user)
    if (path === 'GET /v1/account') return json(res,await status(token))
    if (path !== 'POST /v1/assist') throw new Failure(404,'unknown_route')
    const request = req.headers['idempotency-key']
    requireInput(typeof request === 'string' && /^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(request))
    const input = await read(req,reviewLimit)
    const body = completion(input)
    const cancel = new AbortController()
    res.on('close',()=>cancel.abort())
    const signal = AbortSignal.any([cancel.signal,AbortSignal.timeout(35000)])
    if (res.destroyed) return
    // completion() has validated these fields. No text, ID, URL or model
    // output becomes a metric name. Count a partial stream only as a failure,
    // even if its HTTP 200 and initial bytes have already left the server.
    const operation = input.polish ? 'polish' : input.kind
    const recordFirst = measure(res,input.practice ? 'practice' : operation,start)
    // Keep an available free use independent of billing, even if the
    // subscription check for a different tool is stalled on another worker.
    const verify = revenueCat ? async()=>{
      // Count assist requests, including waiters sharing another worker's
      // lookup. A failed background refresh need not disrupt a single use.
      count('assist_verification_needed')
      await revenueCat.verifyAllowance(user.incarnation,signal)
        .catch(()=>count('subscription_refresh_failed'))
    } : undefined
    const info = await db.reserve(token,request,input.kind,signal,verify)
    let charge = false
    try {
      signal.throwIfAborted()
      if (revenueCat && info.paid) trackBilling(revenueCat.refresh(user.incarnation))
      const upstream = await generate(body,signal)
      await forward(upstream,res,input,signal,async()=>{
        // A different replica can end this session between translation chunks.
        signal.throwIfAborted()
        await db.account(token,identity.refreshIdentity)
        signal.throwIfAborted()
        if (!res.headersSent) {
          res.setHeader('x-replies-left',info.remaining.reply)
          // forward() authorizes the first visible frame after filtering whitespace.
          if (body.stream) recordFirst()
        }
      })
      charge = true
    } catch (error) {
      // Provider interruptions are refundable, even mid-stream. A caller
      // closing a stream after visible output cannot use that as a free retry.
      charge = res.writableEnded || (cancel.signal.aborted && res.headersSent)
      if (!charge) {
        count('assist_incomplete')
        // A broken stream can already have a successful HTTP status.
        // Count only failures after visible output, excluding client closes.
        if (input.kind === 'translation' && res.headersSent) count('translation_interrupted')
      }
      throw error
    } finally {
      try {
        const result = charge ? await db.complete(user,request) : await db.refund(user,request)
        if (result?.retried) count('assist_settlement_retried')
      } catch {
        // An interrupted write leaves only a bounded pending reservation.
        count('assist_settlement_failed')
      }
    }
  }
  const server = createServer({requestTimeout:12000,headersTimeout:8000,maxHeaderSize:8192}, async (req,res)=>{
    const start = performance.now()
    res.on('finish', ()=>{
      count('http_'+res.statusCode)
      if (req.url === '/v1/assist') {
        const ms = performance.now()-start
        count(ms<1000 ? 'under_1s' : ms<2500 ? 'under_2_5s' : ms<5000 ? 'under_5s' : 'over_5s')
      }
    })
    res.setHeader('cache-control','no-store')
    const path = req.method+' '+req.url
    const probe = path === 'GET /health' || path === 'GET /ready'
    const extra = !probe && active >= concurrency
    if (extra) {
      if (!priority.has(path) || overflow.has(path)) {
        count('capacity_rejected')
        return json(res,{error:'capacity'},503)
      }
      overflow.add(path)
    }
    if (!probe) peak = Math.max(peak,++active)
    routes++
    try { await route(req,res,start) }
    catch (error) {
      if (revenueCat && path === 'POST /v1/assist' && error instanceof Failure &&
          error.message === 'allowance_unverified') count('assist_verification_deferred')
      if (error instanceof Failure && path === 'POST /v1/practice') {
        if (error.message==='practice_limit') count('sponsored_limited')
        if (error.message==='practice_proof' || error.message==='practice_challenge') count('sponsored_unverified')
      }
      if (res.headersSent || res.destroyed) return res.destroy()
      if (error instanceof Failure) {
        const body = {error:error.message}
        if (error.message === 'daily_limit' && error.reset instanceof Date) body.reset = error.reset
        json(res,body,error.status)
      } else json(res,{error:'temporarily_unavailable'},503)
    } finally {
      if (!probe) active--
      if (extra) overflow.delete(path)
      if (--routes === 0) drained?.()
    }
  })
  // Closing HTTP sockets may precede the final database write, particularly
  // after a disconnect. Stop accepting requests, then wait for both barriers.
  server.shutdown = () => shutdown ??= new Promise(resolve=>{
    server.close(()=>{
      if (routes === 0) resolve()
      else drained = resolve
    })
  }).then(()=>Promise.all(billingTasks))
  server.drainCounters = () => {
    const snapshot = {...outcomes,...revenueCat?.drainProviderCounters?.(),active,peak_active:peak}
    peak = active
    outcomes = {}
    return snapshot
  }
  return server
}
