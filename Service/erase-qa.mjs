// Separate one-shot operator worker. Never import into the HTTP process.
// Receipt or webhook data cannot choose the project or the customer ID.
import {readFile} from 'node:fs/promises'
import pg from 'pg'
import {decodeSecret,serviceConfig} from './config.mjs'
import {store} from './store.mjs'
import {sandboxBilling,sandboxConfig} from './revenuecat.mjs'
import {providerBudget} from './revenuecat-provider.mjs'
import {erasureProvider} from './revenuecat-erasure-provider.mjs'

export async function runBatch(env,args,request) {
  const {ssl,stage}=serviceConfig(env)
  const config=sandboxConfig(env)
  if (args.length!==2 || args[0]!=='--erase-isolated-qa' || args[1]!==config.projectID ||
      !env.APPLE_TEAM_ID || !env.APPLE_BUNDLE_ID || !env.NB_QA_ERASURE_KEY_FILE ||
      !env.NB_QA_ERASURE_KEY_FILE.startsWith('/')) throw Error('Explicit QA project and key file required')
  const url=new URL(env.DATABASE_URL)
  if (!url.hostname || url.search || url.hash || !['postgresql:','postgres:'].includes(url.protocol)) {
    throw Error('Invalid database settings')
  }
  const master=decodeSecret(env.MASTER_KEY,'MASTER_KEY')
  const apiKey=(await readFile(env.NB_QA_ERASURE_KEY_FILE,'utf8')).trim()
  if (apiKey===config.apiKey || apiKey===config.webhookKey) throw Error('Independent QA erasure key required')
  const pool=new pg.Pool({connectionString:url.href,ssl,max:4,connectionTimeoutMillis:3000,statement_timeout:5000})
  pool.on('error',()=>console.error('QA cleanup database connection interrupted'))
  try {
    const erase=erasureProvider({projectID:config.projectID,apiKey,customerCeiling:config.customerCeiling},
      request,providerBudget(pool,config.customerCeiling))
    const db=store(pool,master,{salesEnabled:false,revenueCat:sandboxBilling(pool,config)})
    const bound=await pool.query('SELECT 1 FROM service_binding WHERE singleton')
    if (bound.rowCount!==1) throw Error('Expected existing service binding')
    await db.bind({stage,team:env.APPLE_TEAM_ID,bundle:env.APPLE_BUNDLE_ID})
    const results=await db.retryBillingErasures(erase)
    const {rows:[counts]}=await pool.query(`SELECT count(*)::int AS remaining,
      count(*) FILTER(WHERE state='review')::int AS held FROM rc_erasures`)
    return {...results,...counts}
  } finally { await pool.end() }
}

if (import.meta.main) {
  try {
    const result=await runBatch(process.env,process.argv.slice(2),fetch)
    console.log(JSON.stringify(result))
    if (result.held || result.deferred) process.exitCode=2
  } catch {
    console.error('QA cleanup unavailable. Verify isolated project, binding, credentials and database.')
    process.exitCode=1
  }
}
