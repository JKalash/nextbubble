import { createServer } from 'node:http'
import { completion, Failure, forward, requireInput } from './ai.mjs'

async function read(req) {
  requireInput(req.headers['content-type']?.split(';')[0] === 'application/json')
  let size = 0
  const chunks = []
  for await (const chunk of req) {
    size += chunk.length
    if (size > 160000) throw new Failure(413,'too_large')
    chunks.push(chunk)
  }
  let body
  try { body = JSON.parse(Buffer.concat(chunks).toString()) } catch { throw new Failure(400,'invalid_json') }
  requireInput(body && typeof body === 'object' && !Array.isArray(body))
  return body
}

function json(res, value, status=200) {
  res.writeHead(status,{'content-type':'application/json'})
  res.end(JSON.stringify(value))
}

export function api({db, identity, generate, productID, plus, concurrency=64}) {
  let active = 0, peak = 0
  let routes = 0, drained, shutdown
  // A full inference window must not prevent an account from being closed
  // before delivery. Only these exact operations get one extra slot each.
  const priority = new Set(['POST /v1/logout','DELETE /v1/account','POST /v1/apple-events'])
  const overflow = new Set()
  let readiness
  const attempts = new Map()
  const refreshing = new Map()
  const retryAfter = new Map()
  let outcomes = {}
  function count(event) { outcomes[event] = (outcomes[event] ?? 0) + 1 }
  let period = 0
  function guard(key,limit) {
    const minute = Math.floor(Date.now()/60000)
    if (period !== minute) {
      attempts.clear()
      period = minute
      for (const [id,until] of retryAfter) if (until <= Date.now()) retryAfter.delete(id)
    }
    const count = (attempts.get(key) ?? 0)+1
    if (count > limit || attempts.size > 20000) throw new Failure(429,'slow_down')
    attempts.set(key,count)
  }
  async function status(token) {
    const {burst, ...info} = await db.status(token)
    return {...info, productID, plus}
  }
  async function recheckPurchase(user,freshLogin=false) {
    if (!productID || !user.original_id) return
    const now = Date.now()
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
  async function route(req,res) {
    const path = req.method+' '+req.url
    if (path === 'GET /ready') {
      // Concurrent probes share one database round trip under pressure.
      readiness ??= db.ready().finally(()=>{readiness = undefined})
      await readiness
      return json(res,{ok:true})
    }
    if (path === 'GET /health') return json(res,{ok:true})
    if (path === 'POST /v1/apple-events') {
      guard('apple:'+req.socket.remoteAddress,300)
      const {payload} = await read(req)
      requireInput(typeof payload === 'string' && payload.length < 64000)
      const event = await identity.verifyNotification({payload}).catch(()=>{throw new Failure(401,'invalid_notification')})
      if (event) await db.revoked(event)
      return json(res,{ok:true})
    }
    if (path === 'POST /v1/challenge' || path === 'POST /v1/sign-in') {
      // Only trust the socket peer. Production ingress must also rate limit per source.
      guard(req.socket.remoteAddress,300)
      if (path.endsWith('challenge')) return json(res,{nonce:await db.challenge()})
      const {code,nonce} = await read(req)
      requireInput(typeof code === 'string' && code.length>0 && code.length<=4096 &&
        typeof nonce === 'string' && /^[a-zA-Z0-9_-]{43}$/.test(nonce))
      await db.consume(nonce)
      const user = await identity.signIn({code,nonce}).catch(()=>{throw new Failure(401,'apple_sign_in')})
      const token = await db.signIn(user)
      if (productID) await recheckPurchase(await db.account(token,identity.refreshIdentity),true)
      return json(res,{token, account:await status(token)})
    }
    const token = /^Bearer ([a-zA-Z0-9_-]{43})$/.exec(req.headers.authorization)?.[1]
    if (!token) throw new Failure(401,'sign_in')
    if (path === 'POST /v1/logout') {
      await db.logout(token)
      return json(res,{ok:true})
    }
    const user = await db.account(token,identity.refreshIdentity)
    guard(user.id,90)
    if (path === 'DELETE /v1/account') {
      await db.remove(token,identity.revoke)
      return json(res,{ok:true})
    }
    if (path === 'POST /v1/subscription') {
      if (!productID) throw new Failure(403,'store_closed')
      guard('store:'+user.id,8)
      const {transaction} = await read(req)
      requireInput(typeof transaction === 'string' && transaction.length>0 && transaction.length<64000)
      await restorePurchase(user,transaction)
      return json(res,await status(token))
    }
    await recheckPurchase(user)
    if (path === 'GET /v1/account') return json(res,await status(token))
    if (path !== 'POST /v1/assist') throw new Failure(404,'unknown_route')
    const request = req.headers['idempotency-key']
    requireInput(typeof request === 'string' && /^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(request))
    const input = await read(req)
    const body = completion(input)
    const cancel = new AbortController()
    res.on('close',()=>cancel.abort())
    const signal = AbortSignal.any([cancel.signal,AbortSignal.timeout(35000)])
    if (res.destroyed) return
    const info = await db.reserve(token,request,input.kind,signal)
    let charge = false
    try {
      signal.throwIfAborted()
      const upstream = await generate(body,signal)
      await forward(upstream,res,input,signal,async()=>{
        // A provider can return headers long before the first usable content.
        // Confirm this session once at delivery, including across replicas.
        await db.account(token,identity.refreshIdentity)
        signal.throwIfAborted()
        res.setHeader('x-replies-left',info.remaining.reply)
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
    try { await route(req,res) }
    catch (error) {
      if (res.headersSent || res.destroyed) return res.destroy()
      if (error instanceof Failure) json(res,{error:error.message},error.status)
      else json(res,{error:'temporarily_unavailable'},503)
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
  })
  server.drainCounters = () => {
    const snapshot = {...outcomes,active,peak_active:peak}
    peak = active
    outcomes = {}
    return snapshot
  }
  return server
}
