import pg from 'pg'
import { practiceVerifier } from './practice-proof.mjs'
import { apple } from './apple.mjs'
import { store } from './store.mjs'
import { provider } from './ai.mjs'
import { api } from './http.mjs'
import { decodeSecret, serviceConfig, freeAllowance, checkPracticeBudget, proAccounts, freeBudget } from './config.mjs'

const env = process.env
if (env.NB_QA_ERASURE_KEY_FILE!==undefined) throw Error('Remove the erasure credential from the web service')
const {stage, ssl, privateALB, productID, proRequired} = serviceConfig(env)
function required(key) {
  if (!env[key]?.trim()) throw new Error('Missing '+key)
  return env[key]
}
function integer(name, fallback) {
  const value = Number(env[name] ?? fallback)
  if (!Number.isSafeInteger(value) || value<1) throw new Error('Set a positive integer for '+name)
  return value
}
const limits = {
  proRequired,
  salesEnabled:Boolean(productID),
  privatePilot:stage==='eu-staging' && privateALB && !productID,
  free:freeAllowance(env),
  plus:{reply:integer('PLUS_REPLIES',150), guidance:integer('PLUS_GUIDANCE',30), translation:integer('PLUS_TRANSLATIONS',500)},
  practice: env.MAX_DAILY_PRACTICE && env.MAX_DAILY_PRACTICE!=='0' ? integer('MAX_DAILY_PRACTICE') : 0,
  global:integer('MAX_DAILY_REQUESTS'),
  proAccounts:proAccounts(env)
}
let url
try { url = new URL(required('DATABASE_URL')) }
catch { throw new Error('Invalid DATABASE_URL') }
if (!url.hostname || url.search || url.hash || !['postgresql:','postgres:'].includes(url.protocol)) {
  throw new Error('Expected a Postgres host URL without query parameters or fragments')
}
const pool = new pg.Pool({connectionString:url.href,ssl,
  max:integer('DB_POOL',12),connectionTimeoutMillis:stage === 'global' ? 10000 : 3000,statement_timeout:5000,idle_in_transaction_session_timeout:20000})
pool.on('error',()=>console.error('Database connection interrupted'))
checkPracticeBudget(env, {stage, privateALB, productID}, limits)
// The free pilot container deliberately excludes the billing adapter.
if (env.NB_BILLING==='revenuecat-sandbox' || env.NB_BILLING==='revenuecat-production') {
  const {sandboxBilling,revenueCatConfig} = await import('./revenuecat.mjs')
  limits.revenueCat = sandboxBilling(pool,revenueCatConfig(env))
  limits.freeGlobal = freeBudget(limits.global)
}
const db = store(pool,decodeSecret(required('MASTER_KEY'),'MASTER_KEY'),limits)
const identity = apple(env)
const service = api({db, identity, revenueCat:limits.revenueCat, generate:provider(required('OPENAI_API_KEY'),stage),
  verifyPractice:limits.practice ? practiceVerifier(env) : undefined, privateALB,
  trustRenderProxy: env.RENDER === 'true' && !privateALB,
  productID, plus:limits.plus, concurrency:integer('MAX_IN_FLIGHT',64)})
await db.bind({stage,team:required('APPLE_TEAM_ID'),bundle:required('APPLE_BUNDLE_ID')})
  .catch(() => { throw new Error('Check database binding, schema, runtime grants and service configuration') })
await db.clean().catch(() => { throw new Error('Database initialization failed') })
const timer = setInterval(()=>db.clean().catch(()=>console.error('Cleanup failed')),600000)
let retrying
function retryRevocations() {
  retrying ??= db.retryRevocations(identity.revoke).then(({expired,deferred,completed})=>{
    if (expired || deferred || completed) console.log(JSON.stringify({
      apple_revocation_expired:expired,apple_revocation_deferred:deferred,apple_revocation_completed:completed
    }))
  }).catch(()=>console.log(JSON.stringify({apple_revocation_queue_error:1})))
    .finally(()=>{ retrying = undefined })
}
retryRevocations()
const retryTimer = setInterval(retryRevocations,30000)
service.listen(integer('PORT',8080),env.BIND_ADDRESS || '127.0.0.1')
// Aggregate counts only. Avoid URLs, headers, account IDs, raw exceptions and content.
function report() { console.log(JSON.stringify(service.drainCounters())) }
const reporting = setInterval(report,60000)
async function stop() {
  clearInterval(timer)
  clearInterval(retryTimer)
  await Promise.all([service.shutdown(),retrying])
  // Include allowance updates that finished after the last socket closed.
  clearInterval(reporting)
  report()
  await pool.end()
}
process.once('SIGTERM',stop)
process.once('SIGINT',stop)
