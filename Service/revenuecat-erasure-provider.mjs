import {setTimeout as delay} from 'node:timers/promises'
import {erasurePacing} from './revenuecat-provider.mjs'

// For the isolated QA erasure worker only. Customer deletion is project-wide.
// The caller supplies its separate write credential, transport and shared budget.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
const limit = 1024*1024

function check(valid) {
  if (!valid) throw Error('Invalid erasure response')
}

function completeList(body) {
  // Any additional page prevents automated erasure. Never follow a supplied URL.
  check(body?.object==='list' && Array.isArray(body.items) && Object.hasOwn(body,'next_page'))
  return body.next_page===null
}

export function erasureProvider({projectID,apiKey,customerCeiling},request,budget) {
  if (typeof projectID!=='string' || !/^proj[A-Za-z0-9]{4,80}$/.test(projectID) ||
      typeof apiKey!=='string' || !/^sk_[A-Za-z0-9_-]{20,250}$/.test(apiKey) ||
      typeof request!=='function' || typeof budget?.reserve!=='function' || typeof budget.pause!=='function') {
    throw Error('Invalid RevenueCat erasure configuration')
  }
  const {gap}=erasurePacing(customerCeiling)
  const root='https://api.revenuecat.com/v2/projects/'+projectID+'/customers'

  async function call(path,signal,method='GET',allowMissing=false) {
    signal.throwIfAborted()
    if (gap && !allowMissing) await delay(gap,undefined,{signal})
    await budget.reserve('customer','required')
    signal.throwIfAborted()
    const response=await request(root+path,{method,signal,redirect:'error',
      headers:{authorization:'Bearer '+apiKey,accept:'application/json'}})
    if ((response.status!==200 && !(allowMissing && response.status===404)) ||
        Number(response.headers.get('content-length'))>limit) {
      try {
        if (response.status===429) await budget.pause('customer',response.headers.get('retry-after'),
          response.headers.get('revenuecat-rate-limit-current-limit'))
      } finally { await response.body?.cancel() }
      throw Error('RevenueCat unavailable')
    }
    const chunks=[]
    let size=0
    for await (const chunk of response.body) {
      size+=chunk.length
      check(size<=limit)
      chunks.push(chunk)
    }
    signal.throwIfAborted()
    const result=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.concat(chunks,size)))
    if (response.status===404) {
      check(result?.object==='error' && result.type==='resource_missing' && result.retryable===false)
      return null
    }
    check(result && typeof result==='object')
    return result
  }

  return async (customer,queued,signal)=>{
    try {
      check(typeof customer==='string' && uuid.test(customer) && typeof queued==='boolean')
      const timeout=AbortSignal.timeout(10000)
      const deadline=signal ? AbortSignal.any([signal,timeout]) : timeout
      const path='/'+customer
      const owner=await call(path,deadline,'GET',true)
      if (!owner) {
        // A missing project can also produce a 404. Confirm the same customer
        // is absent through a successful, project-scoped exact ID search.
        const match=await call('?search='+customer+'&limit=1',deadline)
        return completeList(match) && match.items.length===0 ? 'missing' : 'review'
      }
      if (owner.object!=='customer' || owner.project_id!==projectID || owner.id!==customer) return 'review'
      if (queued) return 'queued'
      for (const resource of ['subscriptions','purchases']) {
        const records=await call(path+'/'+resource+'?environment=production&limit=1',deadline)
        if (!completeList(records) || records.items.length) return 'review'
      }
      const aliases=await call(path+'/aliases?limit=100',deadline)
      if (!completeList(aliases) || aliases.items.some(item=>item?.object!=='customer.alias' ||
          item.id!==customer)) return 'review'
      const receipt=await call(path,deadline,'DELETE')
      if (receipt.object!=='customer' || receipt.id!==customer ||
          !Number.isSafeInteger(receipt.deleted_at) || receipt.deleted_at<=0) return 'review'
      // The response confirms enqueue only. Later polls use read-only verification.
      return 'queued'
    } catch {
      throw Error('RevenueCat erasure unavailable')
    }
  }
}
