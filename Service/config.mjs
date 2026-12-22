import { X509Certificate } from 'node:crypto'
import defaults from './free-allowance.json' with {type:'json'}

// Same upper bounds as the keyboard's optional timing display. Keep the
// server clock separate from the user's wait, which starts at clipboard read.
export const timingBounds = Object.freeze([500,1000,1500,2000,2500,3000,4000,5000,7500,10000,15000,30000])

// The reviewed EU task uses these defaults. The archive gate reads the same
// numbers. Local tests and other deployments can override individual limits.
export function freeAllowance(env) {
  function count(key, fallback) {
    const value = env[key] === undefined ? fallback : Number(env[key])
    if (!Number.isSafeInteger(value) || value < 1) throw new Error('Set a positive integer for '+key)
    return value
  }
  return {
    reply:count('FREE_REPLIES',defaults.reply),
    guidance:count('FREE_GUIDANCE',defaults.guidance),
    translation:count('FREE_TRANSLATIONS',defaults.translation)
  }
}

// Operator-chosen accounts, named by their RevenueCat customer ID. They get
// fixed higher daily limits without a purchase. The global budget and the
// burst limit still apply. Never commit the IDs.
export const operatorAllowance = Object.freeze({reply:1000,guidance:1000,translation:1000})
export function proAccounts(env) {
  if (env.PRO_ACCOUNTS === undefined || !env.PRO_ACCOUNTS.trim()) return new Set()
  const ids = env.PRO_ACCOUNTS.split(',').map(id=>id.trim().toLowerCase())
  if (ids.length > 20 || !ids.every(id=>/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(id))) {
    throw new Error('Set PRO_ACCOUNTS to at most 20 comma-separated RevenueCat customer IDs')
  }
  if (env.NB_BILLING !== 'revenuecat-production' && env.NB_BILLING !== 'revenuecat-sandbox') {
    throw new Error('PRO_ACCOUNTS requires RevenueCat billing')
  }
  return new Set(ids)
}

// With paid plans, free use and sponsored practice stop at 80% of the daily
// budget so a busy free day cannot lock out subscribers.
export const freeBudget = global => Math.ceil(global*0.8)

// Buffer.from accepts malformed base64. Only accept canonical, single-line encoding.
export function decodeSecret(encoded, name) {
  if (typeof encoded !== 'string' || !encoded || encoded.length > 65536) throw new Error('Invalid ' + name)
  const bytes = Buffer.from(encoded, 'base64')
  if (bytes.toString('base64') !== encoded) throw new Error('Invalid ' + name)
  return bytes
}

function databaseCA(encoded) {
  const bundle = decodeSecret(encoded, 'PG_CA_BASE64').toString('utf8')
  const certs = bundle.match(/-----BEGIN CERTIFICATE-----[A-Za-z0-9+/=\r\n]+-----END CERTIFICATE-----/g)
  try {
    if (certs?.join('').replace(/\s/g, '') === bundle.replace(/\s/g, '') &&
        certs.every(cert => new X509Certificate(cert).ca)) return bundle
  } catch { /* Do not surface certificate bytes in startup diagnostics. */ }
  throw new Error('Invalid PG_CA_BASE64')
}

export function serviceConfig(env) {
  const stage = env.NB_STAGE ?? (env.NODE_ENV === 'production' ? undefined : 'global')
  if (stage !== 'global' && stage !== 'eu-staging') throw new Error('Set NB_STAGE to global or eu-staging')
  const billing = env.NB_BILLING
  const isRCSandbox = billing === 'revenuecat-sandbox'
  const isRCProduction = billing === 'revenuecat-production'
  const isRC = isRCSandbox || isRCProduction
  const qaProRequired = env.NB_QA_PRO_REQUIRED === '1'
  if (env.NB_QA_PRO_REQUIRED !== undefined &&
      (!qaProRequired || !isRCSandbox || env.NB_STAGE !== 'global')) {
    throw Error('NB_QA_PRO_REQUIRED must be 1 and requires the global RevenueCat sandbox')
  }
  const prodProRequired = env.NB_PRO_REQUIRED === '1'
  if (env.NB_PRO_REQUIRED !== undefined &&
      (!prodProRequired || !isRC || env.NB_STAGE !== 'global')) {
    throw Error('NB_PRO_REQUIRED must be 1 and requires global RevenueCat billing')
  }
  const proRequired = qaProRequired || prodProRequired
  if (billing !== undefined || Object.keys(env).some(k=>k.startsWith('REVENUECAT_'))) {
    if (!isRC || env.NB_STAGE!=='global' ||
        env.APPLE_PRODUCT_ID!==undefined || Object.keys(env).some(k=>k.startsWith('APPLE_STORE_'))) {
      throw Error('RevenueCat requires global billing without direct Apple billing')
    }
  }
  if (env.NODE_TLS_REJECT_UNAUTHORIZED === '0') throw new Error('TLS verification is required')
  if (stage === 'eu-staging') {
    // This is an operator attestation, not a way to enable residency on an API key.
    // https://developers.openai.com/api/docs/guides/data-residency
    if (env.NB_EU_PROJECT_CONFIRMED !== 'true') throw new Error('Confirm the EU project with NB_EU_PROJECT_CONFIRMED')
    if (env.APPLE_PRODUCT_ID !== undefined) throw new Error('Remove APPLE_PRODUCT_ID for eu-staging')
    if (Object.keys(env).some(name=>name.startsWith('APPLE_STORE_') && env[name] !== undefined)) {
      throw new Error('Remove APPLE_STORE_ settings for eu-staging')
    }
    if (!env.PG_CA_BASE64) throw new Error('Missing PG_CA_BASE64 for eu-staging')
  } else if (env.NB_EU_PROJECT_CONFIRMED !== undefined) {
    throw new Error('NB_EU_PROJECT_CONFIRMED requires NB_STAGE=eu-staging')
  }
  const privateALB = env.NB_LOGIN_INGRESS === 'private-alb'
  if (env.NB_LOGIN_INGRESS !== undefined && (!privateALB || stage !== 'eu-staging')) {
    throw new Error('NB_LOGIN_INGRESS requires the private EU pilot load balancer')
  }
  const ssl = {rejectUnauthorized:true}
  if (env.PG_CA_BASE64 !== undefined) ssl.ca = databaseCA(env.PG_CA_BASE64)
  return {stage, ssl, privateALB, productID:env.APPLE_PRODUCT_ID || undefined, ...(proRequired && {proRequired})}
}

// Sponsoring a public beta is explicit and independent of private staging.
// Both modes still require a nonempty allowlist and production App Attest.
export function checkPracticeBudget(env, config, limits) {
  const beta = env.NB_BETA_PRACTICE === '1'
  const sponsoredProd = env.NB_SPONSORED_PRACTICE === '1' && env.NB_BILLING === 'revenuecat-production'
  if (env.NB_BETA_PRACTICE !== undefined &&
      (!beta || !limits.practice || env.NB_STAGE !== 'global' || config.stage !== 'global' ||
       config.privateALB || (env.NB_BILLING !== undefined && env.NB_BILLING !== 'revenuecat-production') || config.productID ||
       env.APPLE_BUNDLE_ID !== 'com.jkalash.nextbubble')) {
    throw new Error('NB_BETA_PRACTICE requires a capped free NextBubble beta or production app')
  }
  if (env.NB_SPONSORED_PRACTICE !== undefined &&
      (!sponsoredProd || !limits.practice || env.NB_STAGE !== 'global' || config.stage !== 'global' ||
       config.privateALB || config.productID || env.APPLE_BUNDLE_ID !== 'com.jkalash.nextbubble')) {
    throw new Error('NB_SPONSORED_PRACTICE requires a capped NextBubble production host')
  }
  if (limits.practice && (limits.practice > limits.global ||
      (!beta && !sponsoredProd && !(config.stage === 'eu-staging' && config.privateALB)))) {
    throw new Error('Sponsored practice requires an approved host and a cap within the global budget')
  }
}
