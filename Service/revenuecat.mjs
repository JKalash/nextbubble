import {createHash,timingSafeEqual} from 'node:crypto'
import {Failure,requireInput} from './ai.mjs'
import {providerBudget,revenueCatProvider} from './revenuecat-provider.mjs'

const digest = value=>createHash('sha256').update(value).digest()
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
const unavailable = ()=>new Failure(503,'temporarily_unavailable')

// Only the dedicated sandbox process loads this module. Neither a client
// header nor a webhook can select a project, API URL or billing environment.
export function sandboxConfig(env) {
  if (env.NB_BILLING !== 'revenuecat-sandbox' || env.NB_STAGE !== 'global' ||
      env.APPLE_PRODUCT_ID !== undefined || Object.keys(env).some(k=>k.startsWith('APPLE_STORE_'))) {
    throw Error('RevenueCat sandbox needs a separate service without Apple billing')
  }
  function field(key, pattern) {
    const value = env['REVENUECAT_'+key]
    if (typeof value !== 'string' || !pattern.test(value)) throw Error('Invalid REVENUECAT_'+key)
    return value
  }
  const projectID = field('PROJECT_ID',/^proj[A-Za-z0-9]{4,80}$/)
  const appID = field('APP_ID',/^app[A-Za-z0-9]{4,80}$/)
  const entitlementID = field('ENTITLEMENT_ID',/^entl[A-Za-z0-9]{4,80}$/)
  const apiKey = field('SECRET_KEY',/^sk_[A-Za-z0-9_-]{20,250}$/)
  const webhookKey = field('WEBHOOK_SECRET',/^[A-Za-z0-9_-]{32,160}$/)
  if (apiKey === webhookKey) throw Error('Use independent RevenueCat secrets')
  const products = {}
  for (const plan of ['monthly','annual']) {
    const key = plan.toUpperCase()
    const sku = field(key+'_SKU',/^[a-zA-Z0-9_.-]{1,100}$/)
    const product = field(key+'_PRODUCT_ID',/^prod[A-Za-z0-9]{4,80}$/)
    if (products[product] || Object.values(products).some(p=>p.sku===sku)) throw Error('Duplicate RevenueCat product')
    products[product]={sku,plan}
  }
  return {projectID,appID,entitlementID,products,apiKey,webhookKey}
}

export function sandboxBilling(pool, config, lookup=revenueCatProvider(config,fetch,providerBudget(pool))) {
  const {projectID,appID,entitlementID,products} = config
  const authorization = digest('Bearer '+config.webhookKey)
  // Allocate a strictly ordered attempt before network I/O. A slower response
  // cannot undo a later completed verification (e.g. refund or transfer).
  async function check({customer,profile,periodic=false}, signal, background) {
    // Update and claim work atomically. The second replica re-evaluates the
    // cooldown after acquiring the row lock. No lock is held for network I/O.
    const {rows:[owner]} = await pool.query(`UPDATE rc_access
      SET attempt=attempt+1, attempted_at=clock_timestamp(), connected=true
      WHERE (profile=$1 OR customer=$2) AND
        (NOT $3::boolean OR (subscription IS NOT NULL AND attempted_at < statement_timestamp()-interval '15 seconds'
        AND (checked_at < statement_timestamp()-interval '2 minutes'
          OR (expires_at<=statement_timestamp() AND checked_at<expires_at))))
      RETURNING customer,attempt,attempted_at,
        expires_at > clock_timestamp() AND checked_at > clock_timestamp()-interval '5 minutes' AS active`,[profile,customer,periodic])
    if (!owner) {
      if (profile && !periodic) throw unavailable()
      return
    }
    const task = verify(owner,signal,periodic)
    // Only the assist route may defer a routine check. Reservation still
    // enforces both deadlines independently, even during a provider outage.
    if (periodic && owner.active && background) background(task)
    else await task
  }

  async function verify(owner,signal,periodic) {
    const {customer}=owner
    const verified = await lookup(customer,signal,periodic)
    signal.throwIfAborted()
    if (verified === undefined) throw unavailable()
    await pool.query(`UPDATE rc_access SET subscription=$2, plan=$3, period=$4, renews=$5,
        expires_at=$6, checked_at=$7, applied=$8
      WHERE customer=$1 AND applied<$8 AND attempt>=$8`,
      [customer,verified?.subscriptionID,verified?.plan,verified?.period,verified?.renews,
       verified?.expiresAt,owner.attempted_at,owner.attempt])
  }

  return {
    binding:['revenuecat-sandbox',projectID,appID,entitlementID,products],
    async bind() {
      const {rows:[row]} = await pool.query(`SELECT NOT EXISTS (
        SELECT FROM unnest(ARRAY['rc_access','rc_events']) AS x(rel)
        CROSS JOIN unnest(ARRAY['SELECT','INSERT','UPDATE','DELETE']) AS y(priv)
        WHERE NOT has_table_privilege(rel,priv)) AS ready`)
      if (!row.ready) throw Error('Missing billing grants')
      const limits=await pool.query(`SELECT domain,scheduled_until,paused_until FROM rc_limits
        WHERE has_table_privilege('rc_limits','UPDATE')`)
      if (limits.rowCount!==2) throw Error('Missing RevenueCat rate limits')
      await pool.query('SELECT profile,customer,connected,subscription,plan,period,renews,expires_at,checked_at,attempted_at,attempt,applied FROM rc_access LIMIT 0')
      await pool.query('SELECT digest,lease,complete,expires_at FROM rc_events LIMIT 0')
    },
    async register(db,id) {
      await db.query(`INSERT INTO rc_access(profile) SELECT incarnation FROM accounts WHERE id=$1
        ON CONFLICT (profile) DO NOTHING`,[id])
    },
    async connect(profile) {
      const {rows:[row]} = await pool.query('UPDATE rc_access SET connected=true WHERE profile=$1 RETURNING customer',[profile])
      if (!row) throw unavailable()
      return {billingCustomerID:row.customer}
    },
    async access(db,profile) {
      const {rows:[row]} = await db.query(`SELECT customer,plan,period,renews,expires_at,subscription IS NOT NULL AS known,
        expires_at > statement_timestamp() AND checked_at > statement_timestamp()-interval '5 minutes' AS active
        FROM rc_access WHERE profile=$1`,[profile])
      if (!row) throw unavailable()
      const {customer,plan,period,renews,expires_at:expiresAt,active} = row
      return {billingCustomerID:customer, billingVerificationPending:row.known && !active ? true : undefined,
        revenueCat:active ? {plan,period,renews,expiresAt} : undefined}
    },
    async refresh(profile,explicit=false,background) {
      // No request to RevenueCat for ordinary free users. Recheck previously
      // verified subscriptions periodically and on crossing a renewal.
      await check({profile,periodic:!explicit},AbortSignal.timeout(8000),background)
    },
    authenticate(header) {
      if (typeof header!=='string' || !timingSafeEqual(authorization,digest(header))) {
        throw new Failure(401,'invalid_notification')
      }
    },
    async event({api_version,event}) {
      requireInput(api_version==='1.0' && event && typeof event.id==='string' && event.id.length>0 &&
        event.id.length<=255 && event.app_id===appID && event.environment==='SANDBOX' &&
        typeof event.type==='string' && event.type.length>0)
      if (event.type==='TEST') return
      // A transfer can affect both profiles. Verify the outgoing account
      // first. The unique subscription constraint prevents double delivery.
      const ids = event.type==='TRANSFER'
        ? [event.transferred_from,event.transferred_to]
        : [[event.app_user_id],event.aliases ?? [],[event.original_app_user_id].filter(Boolean)]
      requireInput(ids.every(list=>Array.isArray(list) && list.length<=32 &&
        list.every(value=>typeof value==='string' && value.length<=1500)))
      const customers = [...new Set(ids.flat().filter(id=>uuid.test(id)))]
      if (!customers.length) return
      const hash = digest(event.id)
      const {rows:[job]} = await pool.query(`INSERT INTO rc_events(digest) VALUES ($1)
        ON CONFLICT (digest) DO UPDATE SET lease=EXCLUDED.lease, complete=false, expires_at=EXCLUDED.expires_at
        WHERE rc_events.expires_at <= clock_timestamp() RETURNING lease`,[hash])
      if (!job) {
        const {rows:[prior]} = await pool.query('SELECT complete FROM rc_events WHERE digest=$1',[hash])
        if (prior?.complete) return
        throw unavailable()
      }
      const claim=[hash,job.lease]
      try {
        const signal=AbortSignal.timeout(12000)
        for (const customer of customers) {
          signal.throwIfAborted()
          await check({customer},signal)
        }
        const {rowCount}=await pool.query(`UPDATE rc_events SET complete=true,
          expires_at=clock_timestamp()+interval '7 days' WHERE digest=$1 AND lease=$2`,claim)
        if (!rowCount) throw unavailable()
      } catch {
        await pool.query('DELETE FROM rc_events WHERE digest=$1 AND lease=$2 AND NOT complete',claim)
        throw unavailable()
      }
    },
    async clean() { await pool.query('DELETE FROM rc_events WHERE expires_at<=statement_timestamp()') }
  }
}
