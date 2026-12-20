import { setTimeout as delay } from 'node:timers/promises'

// RevenueCat v2. The subscription grants access. The product lookup only
// verifies which app and SKU the configured RevenueCat product represents.
const customer = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/
const identifier = /^[a-zA-Z0-9_-]{1,255}$/
const origin = 'https://api.revenuecat.com'
const maxBytes = 1024 * 1024

function check(ok) {
  if (!ok) throw new Error('Invalid RevenueCat response')
}

function id(value) {
  return typeof value === 'string' && identifier.test(value)
}

async function parse(response) {
  if (response.status !== 200 || Number(response.headers.get('content-length')) > maxBytes) {
    await response.body?.cancel()
    throw new Error('RevenueCat unavailable')
  }
  let size = 0
  const chunks = []
  for await (const chunk of response.body) {
    size += chunk.length
    check(size <= maxBytes)
    chunks.push(chunk)
  }
  return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)))
}

function items(list) {
  check(list?.object === 'list' && Array.isArray(list.items) &&
    (list.next_page == null || typeof list.next_page === 'string' && list.next_page.length > 0))
  return list.items
}

function subscriptionID(value) {
  // RevenueCat defines this as an opaque string, not an Apple transaction ID.
  return typeof value === 'string' && value.trim().length > 0 && value.length <= 255 &&
    value.isWellFormed() && !/[\u0000-\u001f\u007f]/.test(value)
}

function active(object) {
  // Older v2 responses can omit configuration state.
  return object.state === undefined || object.state === 'active'
}

function renewal(status) {
  if (status === 'will_renew' || status === 'has_already_renewed') return true
  if (status === 'will_not_renew' || status === 'will_pause') return false
  return null
}

function period(status) {
  if (status === 'active') return 'paid'
  if (status === 'trialing') return 'trial'
  if (status === 'in_grace_period') return 'grace'
  return null
}

function customerWindow(rate,priority) {
  const spacing=Math.ceil(72000/rate)
  // At the default rate, let discretionary refreshes borrow six slots.
  // Leave the next 18 for blocked users and the final 36 for store events.
  const window=priority==='interactive' ? 9000 : priority==='background' ? 900 : 3600
  const ceiling=priority==='interactive' ? 256 : priority==='background' ? 64 : 128
  return {spacing,burst:Math.max(1,Math.min(ceiling,Math.floor(window/spacing)))}
}

// One erasure can need five successive checks including the final request.
// Keep the batch within one required burst. If even one job cannot fit,
// pace that job locally. The shared ledger still authorizes each call.
export function erasurePacing(ceiling=480) {
  const {spacing,burst}=customerWindow(Math.min(ceiling,480),'required')
  return {batch:Math.max(1,Math.min(4,Math.floor(burst/5))),gap:burst<5 ? spacing : 0}
}

// Each provider request, including every page, consumes one slot. Replicas
// share a database and a dedicated key. A rolling minute can spend at most
// the burst plus the refill. Leave spare capacity for store events and restores.
export function providerBudget(pool,customerCeiling=480,now=()=>performance.now()) {
  if (!Number.isInteger(customerCeiling) || customerCeiling<1 || customerCeiling>24000) {
    throw Error('Invalid RevenueCat customer ceiling')
  }
  // An operator setting alone can never raise the default. Each process must
  // have a recent successful response from the pinned customer endpoint.
  // Report only aggregate customer capacity. Do not retain response
  // headers, request URLs, customer identifiers or individual events.
  let counters={}
  function drainCounters() {
    const snapshot=counters
    counters={}
    return snapshot
  }
  let confirmed=480, until=0, probing
  // Only successful observations can authorize an increase. Expiry, an
  // absent header or a throttle must never raise a known lower limit.
  const fallbackRate=()=>Math.min(480,confirmed)
  const parseLimit=header=>typeof header==='string' && /^[1-9][0-9]{0,7}$/.test(header) ? Number(header) : null
  function observe(domain,header) {
    if (domain!=='customer') return
    const rate=parseLimit(header)
    if (rate===null) {
      counters.rc_limit_unknown=(counters.rc_limit_unknown??0)+1
    } else {
      counters.rc_limit_samples=(counters.rc_limit_samples??0)+1
      counters.rc_limit_min_rpm=Math.min(counters.rc_limit_min_rpm??rate,rate)
      counters.rc_limit_max_rpm=Math.max(counters.rc_limit_max_rpm??rate,rate)
      counters.rc_ceiling_rpm=customerCeiling
    }
    confirm(rate??fallbackRate())
  }
  function confirm(rate) {
    confirmed=rate
    until=now()+60000
    probing?.resolve()
    probing=undefined
  }
  let waiting=false
  async function reserve(domain,priority,signal) {
    // All three tiers advance the same clock. A refresh that could wait
    // must leave headroom for a request blocked on proof. Restores and
    // webhooks retain their own headroom above both.
    check(['background','required','interactive'].includes(priority))
    const background=priority==='background', interactive=priority==='interactive'
    let spacing=1250, burst=interactive ? 10 : background ? 2 : 4
    if (domain==='customer') {
      // Only a higher-capacity deployment has a cold-start probe. Reuse
      // the first normal lookup, without a separate customer or API call.
      if (customerCeiling>480 && now()>=until) {
        if (probing) await probing.promise
        else {
          const first=probing=Promise.withResolvers()
          const timer=setTimeout(()=>first.resolve(),350)
          timer.unref()
          first.promise.then(()=>{
            clearTimeout(timer)
            if (probing===first) probing=undefined
          })
        }
      }
      const rate=Math.min(customerCeiling,now()<until ? confirmed : fallbackRate())
      const customer=customerWindow(rate,priority)
      spacing=customer.spacing
      burst=customer.burst
    }
    signal?.throwIfAborted()
    const {rowCount}=await pool.query(`UPDATE rc_limits SET
      scheduled_until=greatest(statement_timestamp(),scheduled_until)+$2*interval '1 millisecond'
      WHERE domain=$1 AND paused_until<=statement_timestamp()
        AND scheduled_until<=statement_timestamp()+$3*interval '1 millisecond'`,
      [domain,spacing,(burst-1)*spacing])
    // Give one blocked subscription lookup per worker a single refill.
    // No DB client is held. A fresh reservation sees pauses and rate changes.
    if (rowCount===0 && signal && !waiting && domain==='customer' &&
        priority==='required' && spacing<=150) {
      waiting=true
      try {
        await delay(spacing+5,undefined,{signal})
        return await reserve(domain,priority,signal)
      } finally { waiting=false }
    }
    if (domain==='customer' && rowCount===0) {
      // Only count a final refusal, not the initial attempt before a refill.
      const key='rc_denied_'+priority
      counters[key]=(counters[key]??0)+1
    }
    check(rowCount===1)
  }

  async function pause(domain, value, limit) {
    if (domain==='customer') {
      counters.rc_customer_429=(counters.rc_customer_429??0)+1
      confirm(Math.min(fallbackRate(),parseLimit(limit)??480))
    }
    // RevenueCat specifies seconds. Never discard an existing longer pause.
    const seconds=/^[0-9]{1,6}$/.test(value) && Number(value)>0 ? Number(value) : 60
    await pool.query(`UPDATE rc_limits SET
      paused_until=greatest(paused_until,clock_timestamp()+$2*interval '1 second')
      WHERE domain=$1`,[domain,seconds])
  }

  return {reserve,pause,observe,drainCounters}
}

export function revenueCatProvider({projectID, appID, entitlementID, products, apiKey, environment = 'sandbox', allowSandboxReview = false}, request = fetch, budget) {
  if (request === fetch && !budget) throw Error('A shared provider budget is required')
  if (environment !== 'sandbox' && environment !== 'production') throw new Error('Invalid RevenueCat environment')
  const plans = new Map(Object.entries(products ?? {}))
  const skus = new Set()
  const labels = new Set()
  for (const [key,product] of plans) {
    if (!id(key) || !['weekly','monthly','annual'].includes(product?.plan) ||
        typeof product.sku !== 'string' || !/^[a-zA-Z0-9_.-]{1,255}$/.test(product.sku)) {
      throw new Error('Invalid RevenueCat products')
    }
    skus.add(product.sku)
    labels.add(product.plan)
  }
  const minPlans = environment === 'production' ? 1 : 2
  if (![projectID,appID,entitlementID].every(id) || plans.size < minPlans || plans.size > 3 ||
      skus.size !== plans.size || labels.size !== plans.size ||
      typeof apiKey !== 'string' || !/^[!-~]{1,4096}$/.test(apiKey)) {
    throw new Error('Invalid RevenueCat settings')
  }

  const root = origin+'/v2/projects/'+projectID
  const verifiedUntil = new Map()
  const catalogueReads = new Map()
  async function get(url, signal, domain, priority) {
    signal.throwIfAborted()
    await budget?.reserve(domain,priority,signal)
    signal.throwIfAborted()
    const response = await request(url, {redirect:'error', signal,
      headers:{authorization:'Bearer '+apiKey, accept:'application/json'}})
    if (response.status===429) {
      try { await budget?.pause(domain,response.headers.get('retry-after'),
        response.headers.get('revenuecat-rate-limit-current-limit')) }
      finally { await response.body?.cancel() }
      throw new Error('RevenueCat rate limited')
    }
    const result = await parse(response)
    signal.throwIfAborted()
    if (domain==='customer') {
      items(result)
      budget?.observe?.(domain,response.headers.get('revenuecat-rate-limit-current-limit'))
    }
    return result
  }

  async function matchesProduct(entitlement, productID, signal, priority) {
    // The customer endpoint need not expand entitlement.products. Cache
    // successful catalogue checks only. Never cache a customer's access.
    let product
    if (entitlement.products != null) {
      product = items(entitlement.products).find(item=>item.id === productID)
      if (!product && !entitlement.products.next_page) return false
    }
    if (!product) {
      if (verifiedUntil.get(productID) > Date.now()) return true
      // Only public catalogue metadata can cross customer requests. Each
      // waiter keeps its own deadline, independent of the first subscriber.
      let read = catalogueReads.get(productID)
      if (!read) {
        read = get(root+'/products/'+productID, AbortSignal.timeout(5000), 'catalogue', priority)
          .finally(()=>catalogueReads.delete(productID))
        catalogueReads.set(productID,read)
      }
      const cancelled = Promise.withResolvers()
      const abort = ()=>cancelled.reject(signal.reason)
      signal.addEventListener('abort',abort,{once:true})
      try { product = await Promise.race([read,cancelled.promise]) }
      finally { signal.removeEventListener('abort',abort) }
      signal.throwIfAborted()
    }
    check(product?.object === 'product' && product.id === productID &&
      typeof product.app_id === 'string' && typeof product.store_identifier === 'string')
    if (!active(product) || product.type !== 'subscription' || product.app_id !== appID ||
        product.store_identifier !== plans.get(productID).sku) {
      verifiedUntil.delete(productID)
      return false
    }
    verifiedUntil.set(productID, Date.now()+300000)
    return true
  }

  async function candidate(sub, customerID, expectedEnv, signal, priority) {
    // On transfer, original_customer_id can refer to the former owner.
    if (sub.customer_id !== customerID || sub.environment !== expectedEnv ||
        sub.store !== 'app_store' || sub.ownership !== 'purchased' || !plans.has(sub.product_id)) return null
    check(typeof sub.gives_access === 'boolean' && typeof sub.status === 'string')
    const kind = period(sub.status)
    if (!sub.gives_access || !kind) return null
    const start = sub.current_period_starts_at
    const end = sub.current_period_ends_at
    check(Number.isSafeInteger(start) && start > 0 && Number.isSafeInteger(end) &&
      end > start && Number.isFinite(new Date(end).getTime()) &&
      (sub.ends_at === null || Number.isSafeInteger(sub.ends_at) && sub.ends_at >= end))
    // Recheck at the period boundary even if the following period has
    // already been paid for. Its product or access could be different.
    const now = Date.now()
    if (start > now || end <= now) return null
    const entitlement = items(sub.entitlements).find(item=>item.id === entitlementID)
    if (!entitlement) {
      check(!sub.entitlements.next_page)
      return null
    }
    check(entitlement.object === 'entitlement')
    if (!active(entitlement) || entitlement.project_id !== projectID ||
        !await matchesProduct(entitlement,sub.product_id,signal,priority)) return null
    return {subscriptionID:sub.id, plan:plans.get(sub.product_id).plan, period:kind,
      renews:renewal(sub.auto_renewal_status), expiresAt:new Date(end)}
  }

  async function fetchBest(customerID, expectedEnv, deadline, priority) {
    const endpoint = root+'/customers/'+customerID+'/subscriptions'
    const seen = new Set()
    let best = null, after = ''
    for (let page=0;page<5;page++) {
      const list = await get(endpoint+'?environment='+expectedEnv+'&limit=100'+after,deadline,'customer',priority)
      const records = items(list)
      check(records.length <= 100)
      for (const sub of records) {
        check(sub?.object === 'subscription' && subscriptionID(sub.id) && !seen.has(sub.id))
        seen.add(sub.id)
        const next = await candidate(sub,customerID,expectedEnv,deadline,priority)
        if (next && (!best || next.expiresAt > best.expiresAt)) best = next
      }
      if (!list.next_page) return best?.expiresAt > Date.now() ? best : null
      // Never follow a supplied URL with the server key. Recreate the
      // next request from the last validated ID and pin the environment.
      const cursor = records.at(-1)?.id
      check(cursor)
      after = '&starting_after='+encodeURIComponent(cursor)
    }
    throw new Error('Incomplete RevenueCat result')
  }

  return async (customerID, signal, priority='interactive') => {
    try {
      check(typeof customerID === 'string' && customer.test(customerID))
      const timeout = AbortSignal.timeout(5000)
      const deadline = signal ? AbortSignal.any([signal,timeout]) : timeout
      const primary = await fetchBest(customerID, environment, deadline, priority)
      if (primary || environment !== 'production' || !allowSandboxReview) return primary
      return await fetchBest(customerID, 'sandbox', deadline, priority)
    } catch {
      // Neither transport errors nor parsing failures may expose credentials,
      // customer IDs, subscription records, or provider response text.
      throw new Error('RevenueCat verification unavailable')
    }
  }
}
