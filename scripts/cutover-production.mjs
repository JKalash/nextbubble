#!/usr/bin/env node
/**
 * NextBubble App Store 1.0 — Production Billing Cutover Helper
 *
 * Zero-dependency Node script that validates all production 1.0 invariants
 * against the real Service/config.mjs and Service/revenuecat.mjs validators,
 * computes the exact Neon `service_binding` HMAC-SHA256 SQL when MASTER_KEY is
 * supplied, and prepares (or atomically applies via Render REST API) the exact
 * Render environment variable update for `nextbubble-api`.
 *
 * SECURITY:
 *   - Reads secrets ONLY from process.env (never from CLI arguments or disk).
 *   - NEVER writes secrets to disk.
 *   - NEVER prints secrets in plaintext (all secret values are redacted).
 *
 * USAGE:
 *   # 1. Dry-run validation + SQL + Render cutover plan (default, zero network calls)
 *   REVENUECAT_PROJECT_ID=proj... \
 *   REVENUECAT_APP_ID=app... \
 *   REVENUECAT_ENTITLEMENT_ID=entl... \
 *   REVENUECAT_SECRET_KEY=sk_... \
 *   REVENUECAT_WEBHOOK_SECRET=... \
 *   REVENUECAT_WEEKLY_SKU=... \
 *   REVENUECAT_WEEKLY_PRODUCT_ID=prod... \
 *   REVENUECAT_ANNUAL_SKU=... \
 *   REVENUECAT_ANNUAL_PRODUCT_ID=prod... \
 *   MASTER_KEY=... \
 *   node scripts/cutover-production.mjs
 *
 *   # 2. Preview live diff against Render (read-only GET, does NOT modify Render)
 *   RENDER_API_KEY=rnd_... node scripts/cutover-production.mjs --apply
 *
 *   # 3. Atomically save merged env vars on Render (does NOT auto-deploy yet)
 *   RENDER_API_KEY=rnd_... node scripts/cutover-production.mjs --apply --confirm
 *
 *   # 4. Atomically save AND trigger a deploy (only after Neon SQL + service_binding!)
 *   RENDER_API_KEY=rnd_... node scripts/cutover-production.mjs --apply --confirm --deploy
 *
 *   # 5. Run built-in self-test suite with synthetic dummy values
 *   node scripts/cutover-production.mjs --self-test
 *
 * FLAGS:
 *   --dry-run              Validate and print cutover plan without touching Render (default)
 *   --apply                Fetch live Render env vars via Render REST API and merge atomically
 *   --confirm              Required with --apply to execute the PUT /env-vars write
 *   --deploy               Optional with --apply --confirm to trigger a Render deploy after PUT
 *   --service-id <id>      Override Render service ID (default: srv-dci2hfivcj2c73dkmv4g)
 *   --pro-required         Enable NB_PRO_REQUIRED=1 instead of freemium launch (unset)
 *   --no-sandbox-review    Omit REVENUECAT_ALLOW_SANDBOX_REVIEW (use only after App Review)
 *   --allow-custom-limits  Allow non-default FREE_TRANSLATIONS / MAX_DAILY_PRACTICE / PRACTICE_BUILDS
 *   --allow-monthly        Allow REVENUECAT_MONTHLY_SKU + REVENUECAT_MONTHLY_PRODUCT_ID alongside weekly/annual
 *   --self-test            Run self-tests with synthetic valid & invalid configurations
 *   -h, --help             Show this help
 */

import assert from 'node:assert/strict'
import { createHmac, randomBytes } from 'node:crypto'
import { realpathSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import {
  checkPracticeBudget,
  decodeSecret,
  freeAllowance,
  serviceConfig,
} from '../Service/config.mjs'
import { revenueCatConfig } from '../Service/revenuecat.mjs'

export const DEFAULT_SERVICE_ID = 'srv-dci2hfivcj2c73dkmv4g'
export const DEFAULT_SERVICE_NAME = 'nextbubble-api'
export const DEFAULT_SERVICE_URL = 'https://nextbubble-api.onrender.com'
export const RENDER_API_BASE = 'https://api.render.com/v1'

export const REQUIRED_RC_KEYS = Object.freeze([
  'REVENUECAT_PROJECT_ID',
  'REVENUECAT_APP_ID',
  'REVENUECAT_ENTITLEMENT_ID',
  'REVENUECAT_SECRET_KEY',
  'REVENUECAT_WEBHOOK_SECRET',
  'REVENUECAT_WEEKLY_SKU',
  'REVENUECAT_WEEKLY_PRODUCT_ID',
  'REVENUECAT_ANNUAL_SKU',
  'REVENUECAT_ANNUAL_PRODUCT_ID',
])

export const CORE_PRESERVED_KEYS = Object.freeze([
  'NB_STAGE',
  'APPLE_BUNDLE_ID',
  'APPLE_TEAM_ID',
  'MAX_DAILY_REQUESTS',
  'MAX_IN_FLIGHT',
  'DB_POOL',
  'DATABASE_URL',
  'MASTER_KEY',
  'OPENAI_API_KEY',
  'APPLE_SIGN_IN_KEY_ID',
  'APPLE_SIGN_IN_KEY_BASE64',
])

export const REQUIRED_EXISTING_RENDER_SECRETS = Object.freeze([
  'DATABASE_URL',
  'MASTER_KEY',
  'OPENAI_API_KEY',
  'APPLE_SIGN_IN_KEY_ID',
  'APPLE_SIGN_IN_KEY_BASE64',
])

export const FORBIDDEN_EXACT_KEYS = Object.freeze([
  'NB_BETA_PRACTICE',
  'NB_QA_PRO_REQUIRED',
  'APPLE_PRODUCT_ID',
  'NB_EU_PROJECT_CONFIRMED',
  'NB_LOGIN_INGRESS',
  'NB_QA_ERASURE_KEY_FILE',
  'NODE_TLS_REJECT_UNAUTHORIZED',
])

export const SECRET_KEYS = new Set([
  'REVENUECAT_SECRET_KEY',
  'REVENUECAT_WEBHOOK_SECRET',
  'MASTER_KEY',
  'RENDER_API_KEY',
  'DATABASE_URL',
  'OPENAI_API_KEY',
  'APPLE_SIGN_IN_KEY_ID',
  'APPLE_SIGN_IN_KEY_BASE64',
])

export const LAUNCH_DEFAULTS = Object.freeze({
  NB_STAGE: 'global',
  NB_BILLING: 'revenuecat-production',
  APPLE_BUNDLE_ID: 'com.jkalash.nextbubble',
  APPLE_TEAM_ID: '43S54AHEMG',
  MAX_DAILY_REQUESTS: '2000',
  FREE_REPLIES: '60',
  FREE_GUIDANCE: '15',
  FREE_TRANSLATIONS: '10',
  PLUS_REPLIES: '150',
  PLUS_GUIDANCE: '30',
  PLUS_TRANSLATIONS: '500',
  NB_SPONSORED_PRACTICE: '1',
  MAX_DAILY_PRACTICE: '200',
  PRACTICE_BUILDS: '305+',
  REVENUECAT_ALLOW_SANDBOX_REVIEW: '1',
})

// Mirror Service/practice-proof.mjs:48-51 without importing node_modules (cbor2 / node-app-attest)
const PRACTICE_MIN_RE = /^([1-9]\d{0,8})\+$/
const PRACTICE_LIST_RE = /^[1-9]\d{0,8}(?:,[1-9]\d{0,8}){0,9}$/

export function isSecretKey(key) {
  return (
    SECRET_KEYS.has(key) ||
    /(?:SECRET|TOKEN|PASSWORD|PRIVATE|API_KEY|KEY_BASE64|MASTER_KEY)$/i.test(key)
  )
}

export function redactValue(key, value) {
  if (!isSecretKey(key)) return String(value)
  const len = typeof value === 'string' ? value.length : 0
  return `<REDACTED (${len} chars)>`
}

export function isForbiddenKey(key) {
  return FORBIDDEN_EXACT_KEYS.includes(key) || key.startsWith('APPLE_STORE_')
}

function parsePositiveInt(env, name, fallback) {
  const raw = env[name] ?? fallback
  const value = Number(raw)
  if (!Number.isSafeInteger(value) || value < 1) {
    throw new Error(`Set a positive integer for ${name}`)
  }
  return value
}

function validateDatabaseUrl(raw) {
  let url
  try {
    url = new URL(raw)
  } catch {
    throw new Error('Invalid DATABASE_URL')
  }
  if (
    !url.hostname ||
    url.search ||
    url.hash ||
    !['postgresql:', 'postgres:'].includes(url.protocol)
  ) {
    throw new Error('Expected DATABASE_URL without query parameters (no ?sslmode=...) or fragments')
  }
}

export function computeServiceBindingSQL({ stage, team, bundle, rc, masterKey }) {
  const masterBytes = decodeSecret(masterKey, 'MASTER_KEY')
  if (masterBytes.length !== 32) {
    throw new Error('MASTER_KEY must decode to 32 bytes')
  }
  // Exact payload layout & key order from Service/store.mjs:231 and Service/revenuecat.mjs:139
  const bindingTuple = [
    stage,
    team,
    bundle,
    rc.mode,
    rc.projectID,
    rc.appID,
    rc.entitlementID,
    rc.products,
  ]
  const payload = JSON.stringify(bindingTuple)
  const tag = createHmac('sha256', masterBytes)
    .update('service-binding:v1:')
    .update(payload)
    .digest('hex')
  return {
    tag,
    payload,
    sql: `UPDATE service_binding SET tag = decode('${tag}', 'hex') WHERE singleton;`,
  }
}

/**
 * Validates all production 1.0 invariants against Service/config.mjs and
 * Service/revenuecat.mjs, plus client paywall and 1.0 launch policy checks.
 *
 * Returns a structured cutover plan with:
 *   - envToSet: exact non-secret + secret Render env vars to set/update
 *   - keysToDelete: keys that must be absent on Render
 *   - summary: validated non-secret metadata
 *   - binding: { tag, payload, sql } when MASTER_KEY is provided, else null
 *   - errors: [] (non-empty when invalid)
 */
export function validateCutover(inputEnv, options = {}) {
  const {
    proRequired = false,
    allowSandboxReview = true,
    allowCustomLimits = false,
    allowMonthly = false,
  } = options

  const errors = []
  const warnings = []

  // Helper to read raw own property from inputEnv without leaking secrets
  const has = (k) => Object.prototype.hasOwnProperty.call(inputEnv, k) && inputEnv[k] !== undefined

  // 1. Flag forbidden legacy / incompatible keys immediately
  for (const key of Object.keys(inputEnv)) {
    if (inputEnv[key] === undefined) continue
    if (isForbiddenKey(key)) {
      if (key === 'NB_BETA_PRACTICE') {
        errors.push(
          `Forbidden legacy key NB_BETA_PRACTICE is set — delete it completely when switching to NB_SPONSORED_PRACTICE=1`
        )
      } else {
        errors.push(`Forbidden key ${key} is set — delete it completely on Render`)
      }
    }
  }

  // 2. Enforce NB_PRO_REQUIRED policy (must be unset for freemium launch)
  if (!proRequired) {
    if (has('NB_PRO_REQUIRED')) {
      errors.push(
        `NB_PRO_REQUIRED must be UNSET (deleted) for freemium launch (setting NB_PRO_REQUIRED=0 or "" crashes startup; pass --pro-required only for Pro-only hard gate)`
      )
    }
  } else if (has('NB_PRO_REQUIRED') && inputEnv.NB_PRO_REQUIRED !== '1') {
    errors.push(`NB_PRO_REQUIRED must be "1" when --pro-required is enabled`)
  }

  // 3. Enforce REVENUECAT_ALLOW_SANDBOX_REVIEW strictness
  // Note: Service/revenuecat.mjs silently treats any non-'1' value as false!
  if (allowSandboxReview) {
    if (has('REVENUECAT_ALLOW_SANDBOX_REVIEW') && inputEnv.REVENUECAT_ALLOW_SANDBOX_REVIEW !== '1') {
      errors.push(
        `REVENUECAT_ALLOW_SANDBOX_REVIEW must be exactly "1" (Service/revenuecat.mjs silently disables sandbox review for values like "true" or "yes")`
      )
    }
  } else if (has('REVENUECAT_ALLOW_SANDBOX_REVIEW')) {
    errors.push(
      `REVENUECAT_ALLOW_SANDBOX_REVIEW must be UNSET when --no-sandbox-review is enabled`
    )
  }

  // 4. Enforce all 9 required RevenueCat production env vars
  for (const key of REQUIRED_RC_KEYS) {
    if (!has(key) || inputEnv[key] === '') {
      errors.push(`Missing required RevenueCat variable: ${key}`)
    }
  }
  if (has('REVENUECAT_SECRET_KEY')) {
    if (inputEnv.REVENUECAT_SECRET_KEY.startsWith('appl_')) {
      errors.push(
        `REVENUECAT_SECRET_KEY looks like an Apple Public SDK key (appl_...); use a RevenueCat Secret API v2 key (sk_...)`
      )
    } else if (inputEnv.REVENUECAT_SECRET_KEY.startsWith('test_')) {
      errors.push(
        `REVENUECAT_SECRET_KEY looks like a Test Store key (test_...); use a Production Secret API v2 key (sk_...)`
      )
    }
  }

  // 5. Monthly product vars (omit both for Weekly + Annual launch unless --allow-monthly)
  const hasMonthlySku = has('REVENUECAT_MONTHLY_SKU')
  const hasMonthlyProd = has('REVENUECAT_MONTHLY_PRODUCT_ID')
  if (hasMonthlySku !== hasMonthlyProd) {
    errors.push(
      `Partial monthly product config: set BOTH REVENUECAT_MONTHLY_SKU and REVENUECAT_MONTHLY_PRODUCT_ID, or omit both`
    )
  } else if (hasMonthlySku && !allowMonthly) {
    errors.push(
      `REVENUECAT_MONTHLY_SKU / REVENUECAT_MONTHLY_PRODUCT_ID are set, but 1.0 launch is Weekly + Annual only (pass --allow-monthly if intentional)`
    )
  }

  // 6. Build the candidate runtime env for Service/config.mjs + Service/revenuecat.mjs
  const candidateEnv = {
    NODE_ENV: 'production',
    NB_STAGE: has('NB_STAGE') ? inputEnv.NB_STAGE : LAUNCH_DEFAULTS.NB_STAGE,
    NB_BILLING: has('NB_BILLING') ? inputEnv.NB_BILLING : LAUNCH_DEFAULTS.NB_BILLING,
    APPLE_BUNDLE_ID: has('APPLE_BUNDLE_ID')
      ? inputEnv.APPLE_BUNDLE_ID
      : LAUNCH_DEFAULTS.APPLE_BUNDLE_ID,
    APPLE_TEAM_ID: has('APPLE_TEAM_ID') ? inputEnv.APPLE_TEAM_ID : LAUNCH_DEFAULTS.APPLE_TEAM_ID,
    MAX_DAILY_REQUESTS: has('MAX_DAILY_REQUESTS')
      ? inputEnv.MAX_DAILY_REQUESTS
      : LAUNCH_DEFAULTS.MAX_DAILY_REQUESTS,
    FREE_REPLIES: has('FREE_REPLIES') ? inputEnv.FREE_REPLIES : LAUNCH_DEFAULTS.FREE_REPLIES,
    FREE_GUIDANCE: has('FREE_GUIDANCE') ? inputEnv.FREE_GUIDANCE : LAUNCH_DEFAULTS.FREE_GUIDANCE,
    FREE_TRANSLATIONS: has('FREE_TRANSLATIONS')
      ? inputEnv.FREE_TRANSLATIONS
      : LAUNCH_DEFAULTS.FREE_TRANSLATIONS,
    PLUS_REPLIES: has('PLUS_REPLIES') ? inputEnv.PLUS_REPLIES : LAUNCH_DEFAULTS.PLUS_REPLIES,
    PLUS_GUIDANCE: has('PLUS_GUIDANCE') ? inputEnv.PLUS_GUIDANCE : LAUNCH_DEFAULTS.PLUS_GUIDANCE,
    PLUS_TRANSLATIONS: has('PLUS_TRANSLATIONS')
      ? inputEnv.PLUS_TRANSLATIONS
      : LAUNCH_DEFAULTS.PLUS_TRANSLATIONS,
    NB_SPONSORED_PRACTICE: has('NB_SPONSORED_PRACTICE')
      ? inputEnv.NB_SPONSORED_PRACTICE
      : LAUNCH_DEFAULTS.NB_SPONSORED_PRACTICE,
    MAX_DAILY_PRACTICE: has('MAX_DAILY_PRACTICE')
      ? inputEnv.MAX_DAILY_PRACTICE
      : LAUNCH_DEFAULTS.MAX_DAILY_PRACTICE,
    PRACTICE_BUILDS: has('PRACTICE_BUILDS')
      ? inputEnv.PRACTICE_BUILDS
      : LAUNCH_DEFAULTS.PRACTICE_BUILDS,
  }

  if (proRequired) {
    candidateEnv.NB_PRO_REQUIRED = '1'
  }
  if (allowSandboxReview) {
    candidateEnv.REVENUECAT_ALLOW_SANDBOX_REVIEW = has('REVENUECAT_ALLOW_SANDBOX_REVIEW')
      ? inputEnv.REVENUECAT_ALLOW_SANDBOX_REVIEW
      : LAUNCH_DEFAULTS.REVENUECAT_ALLOW_SANDBOX_REVIEW
  }
  for (const key of REQUIRED_RC_KEYS) {
    if (has(key)) candidateEnv[key] = inputEnv[key]
  }
  if (hasMonthlySku) candidateEnv.REVENUECAT_MONTHLY_SKU = inputEnv.REVENUECAT_MONTHLY_SKU
  if (hasMonthlyProd) {
    candidateEnv.REVENUECAT_MONTHLY_PRODUCT_ID = inputEnv.REVENUECAT_MONTHLY_PRODUCT_ID
  }
  if (has('REVENUECAT_CUSTOMER_RPM')) {
    candidateEnv.REVENUECAT_CUSTOMER_RPM = inputEnv.REVENUECAT_CUSTOMER_RPM
  }

  // Forward forbidden keys into candidateEnv ONLY if none were already caught?
  // No — keep candidateEnv clean for forbidden keys already reported above, OR
  // let Service/config.mjs catch stage/billing/sponsored-practice mismatches.
  if (candidateEnv.NB_STAGE !== 'global') {
    errors.push(`NB_STAGE must be "global" for production RevenueCat billing`)
  }
  if (candidateEnv.NB_BILLING !== 'revenuecat-production') {
    errors.push(`NB_BILLING must be "revenuecat-production"`)
  }
  if (candidateEnv.APPLE_BUNDLE_ID !== 'com.jkalash.nextbubble') {
    errors.push(`APPLE_BUNDLE_ID must be "com.jkalash.nextbubble"`)
  }
  if (!candidateEnv.APPLE_TEAM_ID?.trim()) {
    errors.push(`APPLE_TEAM_ID must be non-empty`)
  }
  if (candidateEnv.NB_SPONSORED_PRACTICE !== '1') {
    errors.push(`NB_SPONSORED_PRACTICE must be "1"`)
  }

  // 7. Run actual Service/config.mjs: serviceConfig & freeAllowance
  let sc = null
  try {
    sc = serviceConfig(candidateEnv)
  } catch (err) {
    errors.push(`Service/config.mjs serviceConfig(): ${err.message}`)
  }

  let free = null
  try {
    free = freeAllowance(candidateEnv)
  } catch (err) {
    errors.push(`Service/config.mjs freeAllowance(): ${err.message}`)
  }

  // 8. Validate Plus allowances & client paywall invariants (Hosted/App/RevenueCatSandbox.swift)
  let plus = null
  try {
    plus = {
      reply: parsePositiveInt(candidateEnv, 'PLUS_REPLIES', 150),
      guidance: parsePositiveInt(candidateEnv, 'PLUS_GUIDANCE', 30),
      translation: parsePositiveInt(candidateEnv, 'PLUS_TRANSLATIONS', 500),
    }
  } catch (err) {
    errors.push(`Plus allowance invalid: ${err.message}`)
  }

  if (free && plus) {
    if (!allowCustomLimits && free.translation !== 10) {
      errors.push(
        `FREE_TRANSLATIONS must be 10 for 1.0 launch (got ${free.translation}; pass --allow-custom-limits to override)`
      )
    }
    if (plus.guidance < free.guidance) {
      errors.push(
        `PLUS_GUIDANCE (${plus.guidance}) must be >= FREE_GUIDANCE (${free.guidance}) — otherwise iOS blocks checkout with Issue.changedOffer`
      )
    }
    if (plus.reply < free.reply) {
      errors.push(
        `PLUS_REPLIES (${plus.reply}) must be >= FREE_REPLIES (${free.reply}) — otherwise iOS blocks checkout with Issue.changedOffer`
      )
    }
    if (plus.translation < free.translation) {
      errors.push(
        `PLUS_TRANSLATIONS (${plus.translation}) must be >= FREE_TRANSLATIONS (${free.translation}) — otherwise iOS blocks checkout with Issue.changedOffer`
      )
    }
    if (
      plus.reply === free.reply &&
      plus.guidance === free.guidance &&
      plus.translation === free.translation
    ) {
      errors.push(
        `Plus allowances must strictly exceed Free allowances in at least one category (plus == free blocks iOS checkout)`
      )
    }
  }

  // 9. Validate practice budget via actual Service/config.mjs: checkPracticeBudget()
  let practiceCap = null
  let globalCap = null
  try {
    globalCap = parsePositiveInt(candidateEnv, 'MAX_DAILY_REQUESTS', 2000)
  } catch (err) {
    errors.push(err.message)
  }
  try {
    practiceCap = parsePositiveInt(candidateEnv, 'MAX_DAILY_PRACTICE')
  } catch (err) {
    errors.push(err.message)
  }

  if (practiceCap !== null && !allowCustomLimits && practiceCap !== 200) {
    errors.push(
      `MAX_DAILY_PRACTICE must be 200 for 1.0 launch (got ${practiceCap}; pass --allow-custom-limits to override)`
    )
  }

  if (sc && practiceCap !== null && globalCap !== null) {
    try {
      checkPracticeBudget(candidateEnv, sc, { practice: practiceCap, global: globalCap })
    } catch (err) {
      errors.push(`Service/config.mjs checkPracticeBudget(): ${err.message}`)
    }
  }

  // 10. Validate PRACTICE_BUILDS (exact pattern from Service/practice-proof.mjs:48-51)
  const practiceBuilds = candidateEnv.PRACTICE_BUILDS ?? ''
  const isMinSpec = PRACTICE_MIN_RE.test(practiceBuilds)
  const isListSpec = PRACTICE_LIST_RE.test(practiceBuilds)
  if (!isMinSpec && !isListSpec) {
    errors.push(
      `Invalid PRACTICE_BUILDS (${JSON.stringify(practiceBuilds)}): must be "<N>+" (e.g. "305+") or up to 10 comma-separated build numbers`
    )
  } else if (!allowCustomLimits && practiceBuilds !== '305+') {
    errors.push(
      `PRACTICE_BUILDS must be "305+" for 1.0 launch (got ${JSON.stringify(practiceBuilds)}; pass --allow-custom-limits to override)`
    )
  } else if (isListSpec) {
    warnings.push(
      `PRACTICE_BUILDS uses a fixed build list (${practiceBuilds}) instead of a minimum ("305+"); future builds will be silently excluded`
    )
  }

  // 11. Run actual Service/revenuecat.mjs: revenueCatConfig()
  let rc = null
  try {
    rc = revenueCatConfig(candidateEnv)
    const plans = new Set(Object.values(rc.products).map((p) => p.plan))
    if (!plans.has('weekly') || !plans.has('annual')) {
      errors.push(
        `Both weekly and annual RevenueCat products must be configured (found: ${[...plans].join(', ') || 'none'})`
      )
    }
    if (allowSandboxReview && rc.allowSandboxReview !== true) {
      errors.push(`revenueCatConfig().allowSandboxReview expected true`)
    }
    if (!allowSandboxReview && rc.allowSandboxReview !== false) {
      errors.push(`revenueCatConfig().allowSandboxReview expected false`)
    }
  } catch (err) {
    errors.push(`Service/revenuecat.mjs revenueCatConfig(): ${err.message}`)
  }

  // 12. Optional DATABASE_URL format check (if present in inputEnv)
  if (has('DATABASE_URL')) {
    try {
      validateDatabaseUrl(inputEnv.DATABASE_URL)
    } catch (err) {
      errors.push(err.message)
    }
  }

  // 13. Optional MASTER_KEY validation + exact service_binding SQL
  let binding = null
  if (has('MASTER_KEY')) {
    if (sc && rc) {
      try {
        binding = computeServiceBindingSQL({
          stage: sc.stage,
          team: candidateEnv.APPLE_TEAM_ID,
          bundle: candidateEnv.APPLE_BUNDLE_ID,
          rc,
          masterKey: inputEnv.MASTER_KEY,
        })
      } catch (err) {
        errors.push(`MASTER_KEY / service_binding: ${err.message}`)
      }
    } else {
      // Still validate MASTER_KEY format even when RC vars failed
      try {
        const bytes = decodeSecret(inputEnv.MASTER_KEY, 'MASTER_KEY')
        if (bytes.length !== 32) throw new Error('MASTER_KEY must decode to 32 bytes')
      } catch (err) {
        errors.push(`MASTER_KEY: ${err.message}`)
      }
    }
  }

  // 14. Build exact set/delete maps for Render
  const envToSet = {
    NB_STAGE: candidateEnv.NB_STAGE,
    NB_BILLING: candidateEnv.NB_BILLING,
    REVENUECAT_PROJECT_ID: candidateEnv.REVENUECAT_PROJECT_ID ?? '',
    REVENUECAT_APP_ID: candidateEnv.REVENUECAT_APP_ID ?? '',
    REVENUECAT_ENTITLEMENT_ID: candidateEnv.REVENUECAT_ENTITLEMENT_ID ?? '',
    REVENUECAT_SECRET_KEY: candidateEnv.REVENUECAT_SECRET_KEY ?? '',
    REVENUECAT_WEBHOOK_SECRET: candidateEnv.REVENUECAT_WEBHOOK_SECRET ?? '',
    REVENUECAT_WEEKLY_SKU: candidateEnv.REVENUECAT_WEEKLY_SKU ?? '',
    REVENUECAT_WEEKLY_PRODUCT_ID: candidateEnv.REVENUECAT_WEEKLY_PRODUCT_ID ?? '',
    REVENUECAT_ANNUAL_SKU: candidateEnv.REVENUECAT_ANNUAL_SKU ?? '',
    REVENUECAT_ANNUAL_PRODUCT_ID: candidateEnv.REVENUECAT_ANNUAL_PRODUCT_ID ?? '',
    FREE_TRANSLATIONS: candidateEnv.FREE_TRANSLATIONS,
    PLUS_GUIDANCE: candidateEnv.PLUS_GUIDANCE,
    NB_SPONSORED_PRACTICE: candidateEnv.NB_SPONSORED_PRACTICE,
    MAX_DAILY_PRACTICE: candidateEnv.MAX_DAILY_PRACTICE,
    PRACTICE_BUILDS: candidateEnv.PRACTICE_BUILDS,
  }
  if (allowSandboxReview) {
    envToSet.REVENUECAT_ALLOW_SANDBOX_REVIEW = candidateEnv.REVENUECAT_ALLOW_SANDBOX_REVIEW
  }
  if (proRequired) {
    envToSet.NB_PRO_REQUIRED = '1'
  }
  if (has('FREE_REPLIES')) envToSet.FREE_REPLIES = candidateEnv.FREE_REPLIES
  if (has('FREE_GUIDANCE')) envToSet.FREE_GUIDANCE = candidateEnv.FREE_GUIDANCE
  if (has('PLUS_REPLIES')) envToSet.PLUS_REPLIES = candidateEnv.PLUS_REPLIES
  if (has('PLUS_TRANSLATIONS')) envToSet.PLUS_TRANSLATIONS = candidateEnv.PLUS_TRANSLATIONS
  if (hasMonthlySku && allowMonthly) {
    envToSet.REVENUECAT_MONTHLY_SKU = candidateEnv.REVENUECAT_MONTHLY_SKU
    envToSet.REVENUECAT_MONTHLY_PRODUCT_ID = candidateEnv.REVENUECAT_MONTHLY_PRODUCT_ID
  }
  if (has('REVENUECAT_CUSTOMER_RPM')) {
    envToSet.REVENUECAT_CUSTOMER_RPM = candidateEnv.REVENUECAT_CUSTOMER_RPM
  }

  const keysToDelete = [
    ...FORBIDDEN_EXACT_KEYS,
    'APPLE_STORE_*',
    ...(!proRequired ? ['NB_PRO_REQUIRED'] : []),
    ...(!allowSandboxReview ? ['REVENUECAT_ALLOW_SANDBOX_REVIEW'] : []),
    ...(!allowMonthly ? ['REVENUECAT_MONTHLY_SKU', 'REVENUECAT_MONTHLY_PRODUCT_ID'] : []),
  ]

  return {
    ok: errors.length === 0,
    errors,
    warnings,
    envToSet,
    keysToDelete,
    binding,
    summary:
      errors.length === 0 && sc && rc
        ? {
            stage: sc.stage,
            billing: rc.mode,
            environment: rc.environment,
            allowSandboxReview: rc.allowSandboxReview,
            proRequired: Boolean(sc.proRequired),
            projectID: rc.projectID,
            appID: rc.appID,
            entitlementID: rc.entitlementID,
            products: rc.products,
            customerCeiling: rc.customerCeiling,
            free,
            plus,
            practice: {
              sponsored: true,
              maxDaily: practiceCap,
              globalMaxDaily: globalCap,
              builds: practiceBuilds,
            },
          }
        : null,
  }
}

/**
 * Merges current Render service env vars with the validated cutover plan.
 * Fails closed if any required existing core secret (e.g. DATABASE_URL,
 * MASTER_KEY, OPENAI_API_KEY, APPLE_SIGN_IN_KEY_*) is missing from Render.
 */
export function mergeRenderEnvVars(existingList, plan, options = {}) {
  if (!Array.isArray(existingList)) {
    throw new Error('Expected array of existing Render env vars')
  }

  const existingMap = new Map()
  for (const item of existingList) {
    const entry = item?.envVar ?? item
    if (!entry || typeof entry.key !== 'string' || typeof entry.value !== 'string') {
      throw new Error('Unexpected Render env-var item shape')
    }
    existingMap.set(entry.key, entry.value)
  }

  // Safety rail: never wipe a service if expected core secrets are missing
  const missingCore = REQUIRED_EXISTING_RENDER_SECRETS.filter((k) => !existingMap.has(k))
  if (missingCore.length > 0) {
    throw new Error(
      `Refusing bulk PUT: live Render service is missing core secret(s): ${missingCore.join(', ')}`
    )
  }

  const deleteExact = new Set(plan.keysToDelete.filter((k) => !k.endsWith('*')))
  const deletePrefixes = plan.keysToDelete
    .filter((k) => k.endsWith('*'))
    .map((k) => k.slice(0, -1))
  const shouldDelete = (key) =>
    deleteExact.has(key) || deletePrefixes.some((prefix) => key.startsWith(prefix))

  const merged = new Map()
  const diff = { added: [], updated: [], deleted: [], unchanged: [] }

  // 1. Copy existing keys unless slated for deletion
  for (const [key, value] of existingMap.entries()) {
    if (shouldDelete(key)) {
      diff.deleted.push(key)
    } else {
      merged.set(key, value)
    }
  }

  // 2. Apply cutover additions/updates
  for (const [key, value] of Object.entries(plan.envToSet)) {
    if (!existingMap.has(key)) {
      diff.added.push(key)
    } else if (existingMap.get(key) !== value) {
      diff.updated.push(key)
    }
    merged.set(key, value)
  }

  for (const key of merged.keys()) {
    if (!diff.added.includes(key) && !diff.updated.includes(key)) {
      diff.unchanged.push(key)
    }
  }

  // 3. Re-validate the FULL merged environment before any PUT can happen
  const mergedObj = Object.fromEntries(merged.entries())
  const recheck = validateCutover(mergedObj, options)
  if (!recheck.ok) {
    throw new Error(
      `Merged Render environment failed post-merge validation:\n  - ${recheck.errors.join('\n  - ')}`
    )
  }

  // Stable key ordering for deterministic PUT body
  const payload = [...merged.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([key, value]) => ({ key, value }))

  return { payload, mergedObj, diff, recheck }
}

export function formatDryRunReport(plan, { serviceId = DEFAULT_SERVICE_ID } = {}) {
  const lines = []
  const s = plan.summary

  lines.push('=== NextBubble 1.0 Production Cutover — Validation PASSED ===')
  lines.push('')
  lines.push(`Target service: ${DEFAULT_SERVICE_NAME} (${serviceId})`)
  lines.push(`Mode:           ${s.billing} (stage=${s.stage}, proRequired=${s.proRequired})`)
  lines.push(`Sandbox review: ${s.allowSandboxReview ? 'ENABLED (App Review fallback)' : 'DISABLED'}`)
  lines.push(`RC Project/App: ${s.projectID} / ${s.appID} / ${s.entitlementID}`)
  lines.push(
    `RC Products:    ${Object.entries(s.products)
      .map(([id, p]) => `${p.plan}=${p.sku} (${id})`)
      .join(', ')}`
  )
  lines.push(
    `Allowances:     free=${JSON.stringify(s.free)} | plus=${JSON.stringify(s.plus)}`
  )
  lines.push(
    `Practice:       sponsored=${s.practice.sponsored}, cap=${s.practice.maxDaily}/${s.practice.globalMaxDaily}, builds=${s.practice.builds}`
  )

  if (plan.warnings.length > 0) {
    lines.push('')
    lines.push('Warnings:')
    for (const w of plan.warnings) lines.push(`  - ${w}`)
  }

  lines.push('')
  lines.push('--- 1. Neon `service_binding` SQL (run as DB owner BEFORE deploy on in-place DB) ---')
  if (plan.binding) {
    lines.push(`Binding payload: ${plan.binding.payload}`)
    lines.push(plan.binding.sql)
  } else {
    lines.push(
      'MASTER_KEY not set in process.env — pass MASTER_KEY=<base64> to compute exact `UPDATE service_binding` SQL.'
    )
    lines.push(
      '(Skip if using a fresh empty Neon DB or if accounts & pending_revocations are empty and you ran `DELETE FROM service_binding;`.)'
    )
  }

  lines.push('')
  lines.push('--- 2. Render Env Vars to ADD / UPDATE (secrets redacted) ---')
  for (const [key, value] of Object.entries(plan.envToSet)) {
    lines.push(`  ${key}=${redactValue(key, value)}`)
  }

  lines.push('')
  lines.push('--- 3. Render Env Vars to DELETE Completely ---')
  for (const key of plan.keysToDelete) {
    lines.push(`  - ${key}`)
  }

  lines.push('')
  lines.push('--- 4. How to Apply Atomically on Render ---')
  lines.push(
    'Note: Installed Render CLI (v2.19.0) cannot edit service env vars (`render services update` has no --env-var flag).'
  )
  lines.push('Use the Render REST API (`PUT /v1/services/{id}/env-vars`) via this script OR the Dashboard:')
  lines.push('')
  lines.push('  # Option A (Automated atomic merge via Render REST API — preserves existing DB/OpenAI/Apple secrets):')
  lines.push(`  RENDER_API_KEY=... node scripts/cutover-production.mjs --apply`)
  lines.push(`  RENDER_API_KEY=... node scripts/cutover-production.mjs --apply --confirm`)
  lines.push(`  render deploys create ${serviceId} --confirm -o json`)
  lines.push('')
  lines.push('  # Option B (Render Dashboard UI — one atomic Save & Deploy):')
  lines.push(`  https://dashboard.render.com/web/${serviceId}/env`)
  lines.push('')
  lines.push('--- 5. Post-Deploy Verification ---')
  lines.push('  python3 scripts/ship.py check-server HEAD --build <N> --require-maya')
  lines.push(`  curl -fsS "${DEFAULT_SERVICE_URL}/v1/capabilities?build=<N>"`)
  lines.push('  # Expected: {"voiceStudy":1,"sponsoredPractice":true,"billing":"revenuecat-production"}')

  return lines.join('\n')
}

async function renderFetchJson(path, { method = 'GET', apiKey, body } = {}) {
  const res = await fetch(`${RENDER_API_BASE}${path}`, {
    method,
    redirect: 'error',
    signal: AbortSignal.timeout(15000),
    headers: {
      accept: 'application/json',
      authorization: `Bearer ${apiKey}`,
      ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
    },
    ...(body !== undefined ? { body: JSON.stringify(body) } : {}),
  })
  if (!res.ok) {
    // Never dump raw error bodies in case a proxy/API echoes sensitive fields
    throw new Error(`Render API ${method} ${path} failed with HTTP ${res.status}`)
  }
  return res.json()
}

async function fetchAllRenderEnvVars(serviceId, apiKey) {
  const all = []
  let cursor = null
  for (let page = 0; page < 20; page++) {
    const query = cursor ? `?limit=100&cursor=${encodeURIComponent(cursor)}` : '?limit=100'
    const batch = await renderFetchJson(`/services/${encodeURIComponent(serviceId)}/env-vars${query}`, {
      method: 'GET',
      apiKey,
    })
    if (!Array.isArray(batch)) {
      throw new Error('Unexpected Render API response while listing env vars')
    }
    all.push(...batch)
    if (batch.length < 100) return all
    cursor = batch.at(-1)?.cursor
    if (!cursor) return all
  }
  throw new Error('Pagination limit exceeded while reading Render env vars')
}

async function applyToRender(plan, opts) {
  const apiKey = process.env.RENDER_API_KEY
  if (!apiKey?.trim()) {
    console.error('Error: --apply requires RENDER_API_KEY in process.env.')
    console.error('Create a Render API key at https://dashboard.render.com/u/settings#api-keys')
    console.error('or apply manually in the Render Dashboard:')
    console.error(`  https://dashboard.render.com/web/${opts.serviceId}/env`)
    process.exit(1)
  }

  const existing = await fetchAllRenderEnvVars(opts.serviceId, apiKey)
  const { payload, mergedObj, diff, recheck } = mergeRenderEnvVars(existing, plan, opts)

  console.log(`=== Render Env-Var Diff for ${DEFAULT_SERVICE_NAME} (${opts.serviceId}) ===`)
  console.log(
    `Summary: +${diff.added.length} add, ~${diff.updated.length} update, -${diff.deleted.length} delete, =${diff.unchanged.length} keep (total ${payload.length})`
  )
  for (const key of diff.added) {
    console.log(`  + ${key}=${redactValue(key, mergedObj[key])}`)
  }
  for (const key of diff.updated) {
    console.log(`  ~ ${key}=${redactValue(key, mergedObj[key])}`)
  }
  for (const key of diff.deleted) {
    console.log(`  - ${key}`)
  }

  if (recheck.binding) {
    console.log('')
    console.log('--- Neon `service_binding` SQL (computed from merged MASTER_KEY) ---')
    console.log(recheck.binding.sql)
  }

  if (!opts.confirm) {
    console.log('')
    console.log('Dry-preview complete (NO changes written to Render).')
    console.log('Re-run with `--apply --confirm` to execute the atomic PUT /env-vars write.')
    return
  }

  await renderFetchJson(`/services/${encodeURIComponent(opts.serviceId)}/env-vars`, {
    method: 'PUT',
    apiKey,
    body: payload,
  })
  console.log('')
  console.log(`Saved ${payload.length} environment variables atomically on ${opts.serviceId}.`)
  console.log('Note: Render PUT /env-vars does NOT auto-deploy.')

  if (opts.deploy) {
    const deploy = await renderFetchJson(`/services/${encodeURIComponent(opts.serviceId)}/deploys`, {
      method: 'POST',
      apiKey,
      body: { clearCache: 'do_not_clear' },
    })
    console.log(`Triggered deploy: ${deploy?.id ?? 'unknown'}`)
    console.log(`Dashboard: https://dashboard.render.com/web/${opts.serviceId}/deploys/${deploy?.id ?? ''}`)
  } else {
    console.log('After confirming Neon SQL + `service_binding`, trigger the deploy with:')
    console.log(`  render deploys create ${opts.serviceId} --confirm -o json`)
  }
}

function parseArgs(argv) {
  const opts = {
    mode: 'dry-run',
    confirm: false,
    deploy: false,
    serviceId: DEFAULT_SERVICE_ID,
    proRequired: false,
    allowSandboxReview: true,
    allowCustomLimits: false,
    allowMonthly: false,
    help: false,
  }
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]
    switch (arg) {
      case '--dry-run':
        opts.mode = 'dry-run'
        break
      case '--apply':
        opts.mode = 'apply'
        break
      case '--self-test':
        opts.mode = 'self-test'
        break
      case '--confirm':
        opts.confirm = true
        break
      case '--deploy':
        opts.deploy = true
        break
      case '--pro-required':
        opts.proRequired = true
        break
      case '--no-sandbox-review':
        opts.allowSandboxReview = false
        break
      case '--allow-custom-limits':
        opts.allowCustomLimits = true
        break
      case '--allow-monthly':
        opts.allowMonthly = true
        break
      case '--service-id':
        opts.serviceId = argv[++i]
        if (!opts.serviceId || !/^srv-[a-z0-9]+$/.test(opts.serviceId)) {
          throw new Error('Invalid --service-id (expected srv-...)')
        }
        break
      case '-h':
      case '--help':
        opts.help = true
        break
      default:
        throw new Error(`Unknown argument: ${arg}`)
    }
  }
  if (opts.deploy && (!opts.confirm || opts.mode !== 'apply')) {
    throw new Error('--deploy requires both --apply and --confirm')
  }
  return opts
}

function printHelp() {
  console.log(`NextBubble 1.0 Production Cutover Helper

Usage:
  node scripts/cutover-production.mjs [options]

Modes:
  --dry-run              Validate env vars, print Neon binding SQL & Render plan (default)
  --apply                Read live Render env vars via REST API and preview atomic diff
  --apply --confirm      Execute atomic PUT /v1/services/<id>/env-vars (no auto-deploy)
  --apply --confirm --deploy
                         Save env vars and immediately trigger a Render deploy
  --self-test            Run built-in validation, HMAC, redaction & merge self-tests

Options:
  --service-id <id>      Render service ID (default: ${DEFAULT_SERVICE_ID})
  --pro-required         Set NB_PRO_REQUIRED=1 instead of freemium (unset)
  --no-sandbox-review    Omit REVENUECAT_ALLOW_SANDBOX_REVIEW (post-App-Review)
  --allow-custom-limits  Allow non-default FREE_TRANSLATIONS / MAX_DAILY_PRACTICE / PRACTICE_BUILDS
  --allow-monthly        Allow REVENUECAT_MONTHLY_* alongside weekly + annual
  -h, --help             Show this help message`)
}

function runSelfTest() {
  let passed = 0
  const check = (name, fn) => {
    fn()
    passed++
    console.log(`  PASS: ${name}`)
  }

  const synthMasterBytes = randomBytes(32)
  const synthMasterKey = synthMasterBytes.toString('base64')
  const synthSecretKey = 'sk_SyntheticProdSecretKey0123456789abcdef'
  const synthWebhookSecret = 'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90'

  const validEnv = {
    REVENUECAT_PROJECT_ID: 'projProd0001',
    REVENUECAT_APP_ID: 'appProd0001',
    REVENUECAT_ENTITLEMENT_ID: 'entlProd0001',
    REVENUECAT_SECRET_KEY: synthSecretKey,
    REVENUECAT_WEBHOOK_SECRET: synthWebhookSecret,
    REVENUECAT_WEEKLY_SKU: 'com.jkalash.nextbubble.pro.weekly',
    REVENUECAT_WEEKLY_PRODUCT_ID: 'prodWeekly01',
    REVENUECAT_ANNUAL_SKU: 'com.jkalash.nextbubble.pro.yearly',
    REVENUECAT_ANNUAL_PRODUCT_ID: 'prodAnnual01',
    MASTER_KEY: synthMasterKey,
  }

  console.log('Running cutover-production.mjs self-tests...')

  check('valid freemium 1.0 config passes all validators & computes exact service_binding HMAC', () => {
    const plan = validateCutover(validEnv)
    assert.equal(plan.ok, true, plan.errors.join('; '))
    assert.equal(plan.summary.billing, 'revenuecat-production')
    assert.equal(plan.summary.proRequired, false)
    assert.equal(plan.summary.allowSandboxReview, true)
    assert.deepEqual(plan.summary.free, { reply: 60, guidance: 15, translation: 10 })
    assert.deepEqual(plan.summary.plus, { reply: 150, guidance: 30, translation: 500 })
    assert.deepEqual(plan.summary.practice, {
      sponsored: true,
      maxDaily: 200,
      globalMaxDaily: 2000,
      builds: '305+',
    })
    assert.equal('NB_PRO_REQUIRED' in plan.envToSet, false)
    assert.ok(plan.keysToDelete.includes('NB_PRO_REQUIRED'))
    assert.ok(plan.keysToDelete.includes('NB_BETA_PRACTICE'))

    // Independent HMAC verification matching Service/store.mjs:231 + Service/revenuecat.mjs:139
    const expectedPayload = JSON.stringify([
      'global',
      '43S54AHEMG',
      'com.jkalash.nextbubble',
      'revenuecat-production',
      'projProd0001',
      'appProd0001',
      'entlProd0001',
      {
        prodWeekly01: { sku: 'com.jkalash.nextbubble.pro.weekly', plan: 'weekly' },
        prodAnnual01: { sku: 'com.jkalash.nextbubble.pro.yearly', plan: 'annual' },
      },
    ])
    const expectedTag = createHmac('sha256', synthMasterBytes)
      .update('service-binding:v1:')
      .update(expectedPayload)
      .digest('hex')
    assert.equal(plan.binding.payload, expectedPayload)
    assert.equal(plan.binding.tag, expectedTag)
    assert.equal(
      plan.binding.sql,
      `UPDATE service_binding SET tag = decode('${expectedTag}', 'hex') WHERE singleton;`
    )
  })

  check('dry-run report NEVER leaks plaintext secrets', () => {
    const plan = validateCutover(validEnv)
    const report = formatDryRunReport(plan)
    assert.equal(report.includes(synthSecretKey), false, 'Leaked REVENUECAT_SECRET_KEY!')
    assert.equal(report.includes(synthWebhookSecret), false, 'Leaked REVENUECAT_WEBHOOK_SECRET!')
    assert.equal(report.includes(synthMasterKey), false, 'Leaked MASTER_KEY!')
    assert.ok(report.includes('<REDACTED'))
    assert.ok(report.includes(plan.binding.sql))
  })

  check('optional MASTER_KEY can be omitted cleanly', () => {
    const { MASTER_KEY: _, ...withoutMaster } = validEnv
    const plan = validateCutover(withoutMaster)
    assert.equal(plan.ok, true, plan.errors.join('; '))
    assert.equal(plan.binding, null)
    const report = formatDryRunReport(plan)
    assert.ok(report.includes('MASTER_KEY not set'))
  })

  check('pro-required mode sets NB_PRO_REQUIRED=1 and passes serviceConfig', () => {
    const plan = validateCutover({ ...validEnv, NB_PRO_REQUIRED: '1' }, { proRequired: true })
    assert.equal(plan.ok, true, plan.errors.join('; '))
    assert.equal(plan.summary.proRequired, true)
    assert.equal(plan.envToSet.NB_PRO_REQUIRED, '1')
    assert.equal(plan.keysToDelete.includes('NB_PRO_REQUIRED'), false)
  })

  check('missing any of the 9 required RevenueCat vars is rejected', () => {
    for (const key of REQUIRED_RC_KEYS) {
      const env = { ...validEnv }
      delete env[key]
      const plan = validateCutover(env)
      assert.equal(plan.ok, false, `Expected failure when missing ${key}`)
      assert.ok(
        plan.errors.some((e) => e.includes(key)),
        `Expected error mentioning ${key}, got: ${plan.errors.join('; ')}`
      )
    }
  })

  check('malformed RevenueCat IDs, keys, identical secrets, and duplicate products are rejected', () => {
    const badCases = [
      [{ REVENUECAT_PROJECT_ID: 'bad_proj' }, /PROJECT_ID/],
      [{ REVENUECAT_APP_ID: 'test_123456' }, /APP_ID/],
      [{ REVENUECAT_ENTITLEMENT_ID: 'nextbubble_pro' }, /ENTITLEMENT_ID/],
      [{ REVENUECAT_SECRET_KEY: 'appl_PublicSdkKey12345678901234' }, /Apple Public SDK/],
      [{ REVENUECAT_SECRET_KEY: 'test_TestStoreKey12345678901234' }, /Test Store/],
      [{ REVENUECAT_WEBHOOK_SECRET: 'tooshort' }, /WEBHOOK_SECRET/],
      [{ REVENUECAT_WEBHOOK_SECRET: 'Bearer ' + synthWebhookSecret }, /WEBHOOK_SECRET/],
      [{ REVENUECAT_WEBHOOK_SECRET: synthSecretKey }, /independent RevenueCat secrets/],
      [{ REVENUECAT_ANNUAL_SKU: validEnv.REVENUECAT_WEEKLY_SKU }, /Duplicate RevenueCat product/],
      [
        { REVENUECAT_ANNUAL_PRODUCT_ID: validEnv.REVENUECAT_WEEKLY_PRODUCT_ID },
        /Duplicate RevenueCat product/,
      ],
      [{ REVENUECAT_MONTHLY_SKU: 'com.jkalash.nextbubble.pro.monthly' }, /Partial monthly/],
    ]
    for (const [override, pattern] of badCases) {
      const plan = validateCutover({ ...validEnv, ...override })
      assert.equal(plan.ok, false, `Expected failure for ${JSON.stringify(override)}`)
      assert.ok(
        plan.errors.some((e) => pattern.test(e)),
        `Expected ${pattern} for ${JSON.stringify(override)}, got: ${plan.errors.join('; ')}`
      )
    }
  })

  check('NB_PRO_REQUIRED set to 0, "", or 1 in freemium mode is rejected', () => {
    for (const val of ['0', '', 'false', '1']) {
      const plan = validateCutover({ ...validEnv, NB_PRO_REQUIRED: val })
      assert.equal(plan.ok, false, `Expected failure for NB_PRO_REQUIRED=${JSON.stringify(val)}`)
      assert.ok(plan.errors.some((e) => e.includes('NB_PRO_REQUIRED')))
    }
  })

  check('all forbidden legacy & incompatible keys are flagged', () => {
    const forbiddenCases = [
      { NB_BETA_PRACTICE: '1' },
      { NB_BETA_PRACTICE: '0' },
      { NB_BETA_PRACTICE: '' },
      { NB_QA_PRO_REQUIRED: '1' },
      { APPLE_PRODUCT_ID: 'com.jkalash.nextbubble.plus' },
      { APPLE_STORE_APP_ID: '123456' },
      { NB_EU_PROJECT_CONFIRMED: 'true' },
      { NB_LOGIN_INGRESS: 'private-alb' },
      { NB_QA_ERASURE_KEY_FILE: '/run/secrets/erasure' },
      { NODE_TLS_REJECT_UNAUTHORIZED: '0' },
    ]
    for (const bad of forbiddenCases) {
      const key = Object.keys(bad)[0]
      const plan = validateCutover({ ...validEnv, ...bad })
      assert.equal(plan.ok, false, `Expected failure for ${key}`)
      assert.ok(
        plan.errors.some((e) => e.includes(key)),
        `Expected error mentioning ${key}, got: ${plan.errors.join('; ')}`
      )
    }
  })

  check('client paywall allowance traps (PLUS < FREE, plus == free, FREE_TRANSLATIONS != 10) are caught', () => {
    const trap1 = validateCutover({ ...validEnv, FREE_GUIDANCE: '15', PLUS_GUIDANCE: '10' })
    assert.equal(trap1.ok, false)
    assert.ok(trap1.errors.some((e) => e.includes('PLUS_GUIDANCE')))

    const trap2 = validateCutover({ ...validEnv, FREE_REPLIES: '150', PLUS_REPLIES: '100' })
    assert.equal(trap2.ok, false)
    assert.ok(trap2.errors.some((e) => e.includes('PLUS_REPLIES')))

    const trap3 = validateCutover(
      {
        ...validEnv,
        FREE_REPLIES: '60',
        FREE_GUIDANCE: '15',
        FREE_TRANSLATIONS: '10',
        PLUS_REPLIES: '60',
        PLUS_GUIDANCE: '15',
        PLUS_TRANSLATIONS: '10',
      }
    )
    assert.equal(trap3.ok, false)
    assert.ok(trap3.errors.some((e) => e.includes('strictly exceed')))

    const trap4 = validateCutover({ ...validEnv, FREE_TRANSLATIONS: '200' })
    assert.equal(trap4.ok, false)
    assert.ok(trap4.errors.some((e) => e.includes('FREE_TRANSLATIONS must be 10')))
  })

  check('practice & sandbox-review edge cases are caught', () => {
    for (const bad of ['true', 'yes', '0', '']) {
      const p = validateCutover({ ...validEnv, REVENUECAT_ALLOW_SANDBOX_REVIEW: bad })
      assert.equal(p.ok, false, `Expected failure for REVENUECAT_ALLOW_SANDBOX_REVIEW=${bad}`)
      assert.ok(p.errors.some((e) => e.includes('REVENUECAT_ALLOW_SANDBOX_REVIEW')))
    }

    const badPractice = validateCutover({ ...validEnv, NB_SPONSORED_PRACTICE: '0' })
    assert.equal(badPractice.ok, false)

    const overBudget = validateCutover(
      { ...validEnv, MAX_DAILY_PRACTICE: '2500' },
      { allowCustomLimits: true }
    )
    assert.equal(overBudget.ok, false)
    assert.ok(overBudget.errors.some((e) => e.includes('checkPracticeBudget')))

    const badBuilds = validateCutover({ ...validEnv, PRACTICE_BUILDS: 'abc' })
    assert.equal(badBuilds.ok, false)
    assert.ok(badBuilds.errors.some((e) => e.includes('PRACTICE_BUILDS')))

    const wrongBuilds = validateCutover({ ...validEnv, PRACTICE_BUILDS: '305' })
    assert.equal(wrongBuilds.ok, false)
    assert.ok(wrongBuilds.errors.some((e) => e.includes('305+')))
  })

  check('invalid MASTER_KEY and DATABASE_URL with query string are rejected', () => {
    const shortMaster = validateCutover({
      ...validEnv,
      MASTER_KEY: randomBytes(16).toString('base64'),
    })
    assert.equal(shortMaster.ok, false)
    assert.ok(shortMaster.errors.some((e) => e.includes('32 bytes')))

    const badB64 = validateCutover({ ...validEnv, MASTER_KEY: 'not-valid-base64!!!' })
    assert.equal(badB64.ok, false)
    assert.ok(badB64.errors.some((e) => e.includes('Invalid MASTER_KEY')))

    const badDb = validateCutover({
      ...validEnv,
      DATABASE_URL: 'postgresql://nb_runtime:pw@ep-example.eu-central-1.aws.neon.tech/nb?sslmode=require',
    })
    assert.equal(badDb.ok, false)
    assert.ok(badDb.errors.some((e) => e.includes('query parameters')))
  })

  check('Render env-var merge preserves core secrets, removes legacy keys, and validates merged result', () => {
    const plan = validateCutover(validEnv)
    assert.equal(plan.ok, true)

    const existingRenderVars = [
      { cursor: 'c1', envVar: { key: 'NB_STAGE', value: 'global' } },
      { cursor: 'c2', envVar: { key: 'APPLE_BUNDLE_ID', value: 'com.jkalash.nextbubble' } },
      { cursor: 'c3', envVar: { key: 'APPLE_TEAM_ID', value: '43S54AHEMG' } },
      { cursor: 'c4', envVar: { key: 'MAX_DAILY_REQUESTS', value: '2000' } },
      { cursor: 'c5', envVar: { key: 'MAX_IN_FLIGHT', value: '6' } },
      { cursor: 'c6', envVar: { key: 'DB_POOL', value: '4' } },
      {
        cursor: 'c7',
        envVar: {
          key: 'DATABASE_URL',
          value: 'postgresql://nb_runtime:synthetic@ep-example.eu-central-1.aws.neon.tech/neondb',
        },
      },
      { cursor: 'c8', envVar: { key: 'MASTER_KEY', value: synthMasterKey } },
      { cursor: 'c9', envVar: { key: 'OPENAI_API_KEY', value: 'sk-synthetic-openai-key' } },
      { cursor: 'c10', envVar: { key: 'APPLE_SIGN_IN_KEY_ID', value: 'ABCD123456' } },
      { cursor: 'c11', envVar: { key: 'APPLE_SIGN_IN_KEY_BASE64', value: 'c3ludGhldGlj' } },
      // Legacy keys that must be stripped atomically:
      { cursor: 'c12', envVar: { key: 'NB_BETA_PRACTICE', value: '1' } },
      { cursor: 'c13', envVar: { key: 'NB_PRO_REQUIRED', value: '1' } },
      { cursor: 'c14', envVar: { key: 'APPLE_STORE_APP_ID', value: '999999' } },
      { cursor: 'c15', envVar: { key: 'MAX_DAILY_PRACTICE', value: '100' } },
      { cursor: 'c16', envVar: { key: 'PRACTICE_BUILDS', value: '305+' } },
    ]

    const { payload, mergedObj, diff, recheck } = mergeRenderEnvVars(existingRenderVars, plan)
    assert.equal(recheck.ok, true)
    assert.equal(mergedObj.DATABASE_URL.startsWith('postgresql://'), true)
    assert.equal(mergedObj.MASTER_KEY, synthMasterKey)
    assert.equal(mergedObj.OPENAI_API_KEY, 'sk-synthetic-openai-key')
    assert.equal('NB_BETA_PRACTICE' in mergedObj, false)
    assert.equal('NB_PRO_REQUIRED' in mergedObj, false)
    assert.equal('APPLE_STORE_APP_ID' in mergedObj, false)
    assert.equal(mergedObj.NB_SPONSORED_PRACTICE, '1')
    assert.equal(mergedObj.MAX_DAILY_PRACTICE, '200')
    assert.equal(mergedObj.FREE_TRANSLATIONS, '10')
    assert.equal(mergedObj.PLUS_GUIDANCE, '30')
    assert.deepEqual(diff.deleted.sort(), ['APPLE_STORE_APP_ID', 'NB_BETA_PRACTICE', 'NB_PRO_REQUIRED'])
    assert.ok(diff.updated.includes('MAX_DAILY_PRACTICE'))
    assert.equal(payload.length, Object.keys(mergedObj).length)

    // Safety rail: missing core secret on Render aborts merge
    assert.throws(
      () => mergeRenderEnvVars(existingRenderVars.filter((x) => x.envVar.key !== 'MASTER_KEY'), plan),
      /missing core secret\(s\): MASTER_KEY/
    )
  })

  console.log(`\nAll ${passed} self-tests passed.`)
}

async function main() {
  let opts
  try {
    opts = parseArgs(process.argv.slice(2))
  } catch (err) {
    console.error(`Argument error: ${err.message}`)
    process.exit(2)
  }

  if (opts.help) {
    printHelp()
    return
  }

  if (opts.mode === 'self-test') {
    runSelfTest()
    return
  }

  const plan = validateCutover(process.env, opts)
  if (!plan.ok) {
    console.error('=== Production Cutover Validation FAILED ===')
    for (const err of plan.errors) {
      console.error(`  [ERROR] ${err}`)
    }
    if (plan.warnings.length > 0) {
      for (const w of plan.warnings) {
        console.error(`  [WARN]  ${w}`)
      }
    }
    process.exit(1)
  }

  if (opts.mode === 'apply') {
    await applyToRender(plan, opts)
    return
  }

  console.log(formatDryRunReport(plan, opts))
}

if (process.argv[1] && realpathSync(fileURLToPath(import.meta.url)) === realpathSync(process.argv[1])) {
  main().catch((err) => {
    console.error(`Cutover script failed: ${err.message}`)
    process.exit(1)
  })
}
