import { decodeSecret } from './config.mjs'
import { createPrivateKey } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { createRemoteJWKSet, errors, jwtVerify, SignJWT } from 'jose'
import { createRequire } from 'node:module'

const issuer = 'https://appleid.apple.com'
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i
const identifier = /^[a-zA-Z0-9_-]{1,128}$/

function nonempty(value, maxLength) {
  return typeof value === 'string' && value.length <= maxLength && value.trim().length > 0
}

function required(env, name) {
  if (!nonempty(env[name], 4096)) throw new Error('Missing ' + name)
  return env[name].trim()
}

function signingKey(env, name, inlineName) {
  const inline = inlineName && env[inlineName] !== undefined
  if (inline && env[name] !== undefined) throw new Error('Set only one of ' + name + ' or ' + inlineName)
  try {
    const pem = inline ? decodeSecret(env[inlineName], inlineName) : readFileSync(required(env, name))
    const key = createPrivateKey(pem)
    if (key.asymmetricKeyDetails?.namedCurve === 'prime256v1') return key
  } catch { /* Keep key material out of diagnostics. */ }
  throw new Error('Invalid ' + (inline ? inlineName : name))
}

// Preserve only an explicit retry signal for a temporary Apple outage.
class AppleUnavailable extends Error {
  constructor() { super('Apple verification failed'); this.retryable = true }
}

// Avoid passing Apple response bodies, nested errors or transaction IDs to the HTTP layer.
function guarded(operation, retryable) {
  return async input => {
    try {
      return await operation(input)
    } catch (error) {
      if (error instanceof AppleUnavailable) throw error
      if (retryable?.(error)) throw new AppleUnavailable()
      throw new Error('Apple verification failed')
    }
  }
}

function check(condition) {
  if (!condition) throw new Error('Invalid Apple data')
}

export function apple(env) {
  const bundle = required(env, 'APPLE_BUNDLE_ID')
  const team = required(env, 'APPLE_TEAM_ID')
  const kid = required(env, 'APPLE_SIGN_IN_KEY_ID')
  const signing = signingKey(env, 'APPLE_SIGN_IN_KEY_FILE', 'APPLE_SIGN_IN_KEY_BASE64')
  const resolveKey = createRemoteJWKSet(new URL('/auth/keys', issuer))
  // Distinguish an unavailable key service from a token that fails
  // verification. Leave signature and claim checks to jwtVerify.
  async function keys(header, token) {
    try { return await resolveKey(header, token) }
    catch (error) {
      if (error instanceof errors.JWKSNoMatchingKey) throw error
      throw new AppleUnavailable()
    }
  }
  const store = env.APPLE_PRODUCT_ID ? subscriptions(env, bundle) : undefined

  async function post(path, params) {
    const secret = await new SignJWT({})
      .setProtectedHeader({ alg: 'ES256', kid })
      .setSubject(bundle).setIssuer(team).setAudience(issuer)
      .setIssuedAt().setExpirationTime('5m').sign(signing)
    const response = await fetch(issuer + path, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
      body: new URLSearchParams({ client_id: bundle, client_secret: secret, ...params })
    }).catch(() => { throw new AppleUnavailable() })
    if (response.status !== 200) {
      // Only an explicit rejection of the submitted token is conclusive.
      // A bad client secret or broken error response can affect every account.
      if (response.status === 400) {
        const reason = await response.json().catch(()=>null)
        if (reason?.error === 'invalid_token' || reason?.error === 'invalid_grant') return null
      } else {
        await response.body?.cancel().catch(() => {})
      }
      throw new AppleUnavailable()
    }
    return response
  }

  return {
    signIn: guarded(async ({ code, nonce }) => {
      // The caller must consume a one-time server challenge before exchanging the code.
      check(nonempty(code, 4096) && nonempty(nonce, 256) && nonce.length >= 16)
      const result = await post('/auth/token', { code, grant_type: 'authorization_code' })
      check(result)
      const { id_token, refresh_token } = await result.json()
      const { payload } = await jwtVerify(id_token, keys, {
        issuer, audience: bundle, algorithms: ['RS256'], maxTokenAge: '5m',
        requiredClaims: ['sub', 'exp', 'iat', 'nonce']
      })
      check(payload.nonce === nonce && payload.aud === bundle)
      check(nonempty(payload.sub, 256) && nonempty(refresh_token, 8192))
      return { subject: payload.sub, refreshToken: refresh_token }
    }),
    refreshIdentity: guarded(async refreshToken => {
      check(nonempty(refreshToken,8192))
      const result = await post('/auth/token', { grant_type:'refresh_token', refresh_token:refreshToken })
      if (result === null) return null
      const {id_token} = await result.json()
      const {payload} = await jwtVerify(id_token, keys, {
        issuer, audience:bundle, algorithms:['RS256'], maxTokenAge:'5m',
        requiredClaims:['sub','exp','iat']
      })
      check(payload.aud === bundle && nonempty(payload.sub,256))
      return payload.sub
    }),
    verifyNotification: guarded(async ({ payload }) => {
      check(nonempty(payload, 16384))
      const { payload: claims } = await jwtVerify(payload, keys, {
        issuer, audience: bundle, algorithms: ['RS256'], maxTokenAge: '7d', clockTolerance: 30,
        requiredClaims: ['iat', 'jti', 'events']
      })
      check(claims.aud === bundle && nonempty(claims.jti, 256))
      const event = typeof claims.events === 'string' ? JSON.parse(claims.events) : claims.events
      check(nonempty(event?.type, 128))
      // Older notifications and today's documentation use different spellings.
      const type = event.type === 'account-deleted' ? 'account-delete' : event.type
      if (type !== 'consent-revoked' && type !== 'account-delete') return null
      check(nonempty(event.sub, 256) && Number.isSafeInteger(event.event_time))
      const when = event.event_time < 1e12 ? event.event_time * 1000 : event.event_time
      check(when > 0 && when <= (claims.iat + 30) * 1000)
      return { subject: event.sub, type, eventID: claims.jti, occurredAt: new Date(when) }
    }),
    revoke: guarded(async token => {
      check(nonempty(token, 8192))
      const response = await post('/auth/revoke', { token, token_type_hint: 'refresh_token' })
      await response?.body?.cancel()
    }),
    subscription: guarded(async ({ transaction, accountID }) => {
      check(store && nonempty(transaction, 65536))
      const purchase = await store.verify(transaction, accountID)
      return store.refresh({ originalID: purchase.originalTransactionId, accountID })
    }, store?.retryable),
    refreshSubscription: guarded(async input => {
      check(store)
      return store.refresh(input)
    }, store?.retryable)
  }
}

function subscriptions(env, bundle) {
  // The free pilot omits StoreKit dependencies. Paid configurations require them at startup.
  const {
    APIError, APIException, AppStoreServerAPIClient, Environment, InAppOwnershipType,
    SignedDataVerifier, Status, Type, VerificationException, VerificationStatus
  } = createRequire(import.meta.url)('@apple/app-store-server-library')

  // Keep the library's API signing and response validation while bounding transport time.
  class StoreClient extends AppStoreServerAPIClient {
    async makeFetchRequest(path, query, method, body, headers) {
      return fetch(this.urlBase + path + '?' + query, {
        method, body, headers, redirect: 'error', signal: AbortSignal.timeout(8000)
      })
    }
  }

  const product = required(env, 'APPLE_PRODUCT_ID')
  const environment = required(env, 'APPLE_STORE_ENVIRONMENT')
  if (![Environment.PRODUCTION, Environment.SANDBOX].includes(environment)) {
    throw new Error('Invalid APPLE_STORE_ENVIRONMENT')
  }
  const production = environment === Environment.PRODUCTION
  const appID = production ? Number(required(env, 'APPLE_STORE_APP_ID')) : undefined
  if (production && (!Number.isSafeInteger(appID) || appID < 1)) throw new Error('Invalid APPLE_STORE_APP_ID')
  const roots = required(env, 'APPLE_ROOT_CA_FILES').split(',').map(path => readFileSync(path.trim()))
  const verifier = new SignedDataVerifier(roots, true, environment, bundle, appID)
  const key = signingKey(env, 'APPLE_STORE_KEY_FILE')
  const client = new StoreClient(key.export({ type: 'pkcs8', format: 'pem' }),
    required(env, 'APPLE_STORE_KEY_ID'), required(env, 'APPLE_STORE_ISSUER_ID'), bundle, environment)

  async function verify(jws, accountID) {
    check(typeof accountID === 'string' && uuid.test(accountID))
    const purchase = await verifier.verifyAndDecodeTransaction(jws)
    check(purchase.bundleId === bundle && purchase.environment === environment && purchase.productId === product)
    check(purchase.type === Type.AUTO_RENEWABLE_SUBSCRIPTION && purchase.inAppOwnershipType === InAppOwnershipType.PURCHASED)
    check(purchase.appAccountToken?.toLowerCase() === accountID.toLowerCase())
    check(nonempty(purchase.transactionId, 128))
    return purchase
  }

  // An old, correctly signed purchase can have been refunded or renewed since signing.
  async function refresh({ originalID, accountID }) {
    check(typeof originalID === 'string' && identifier.test(originalID))
    check(typeof accountID === 'string' && uuid.test(accountID))
    // The local purchase proof has already been checked. An interrupted or
    // malformed status response should keep the transaction open for retry.
    const result = await client.getAllSubscriptionStatuses(originalID).catch(error => {
      if (!(error instanceof APIException) || [408, 429].includes(error.httpStatusCode) ||
          error.httpStatusCode >= 500 || [APIError.ORIGINAL_TRANSACTION_ID_NOT_FOUND_RETRYABLE,
            APIError.ACCOUNT_NOT_FOUND_RETRYABLE, APIError.APP_NOT_FOUND_RETRYABLE,
            APIError.GENERAL_INTERNAL_RETRYABLE].includes(error.apiError)) throw new AppleUnavailable()
      throw error
    })
    check(result.environment === environment && result.bundleId === bundle)
    check(!production || result.appAppleId === appID)
    const matches = result.data.flatMap(group => group.lastTransactions ?? [])
      .filter(item => item.originalTransactionId === originalID)
    check(matches.length === 1)
    const item = matches[0]
    const latest = await verify(item.signedTransactionInfo, accountID)
    check(latest.originalTransactionId === originalID)
    let end = 0
    if (latest.revocationDate == null && !latest.isUpgraded) {
      if (item.status === Status.ACTIVE) {
        end = latest.expiresDate
      } else if (item.status === Status.BILLING_GRACE_PERIOD) {
        const renewal = await verifier.verifyAndDecodeRenewalInfo(item.signedRenewalInfo)
        check(renewal.originalTransactionId === originalID && renewal.productId === product)
        check(renewal.environment === environment)
        check(renewal.appAccountToken == null || renewal.appAccountToken.toLowerCase() === accountID.toLowerCase())
        end = renewal.gracePeriodExpiresDate
      } else {
        check([Status.EXPIRED, Status.BILLING_RETRY, Status.REVOKED].includes(item.status))
      }
    }
    check(Number.isSafeInteger(end) && end >= 0 && end <= 8640000000000000)
    return { originalID, expiresAt: new Date(end) }
  }
  const retryable = error => error instanceof VerificationException &&
    error.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE
  return { verify, refresh, retryable }
}
