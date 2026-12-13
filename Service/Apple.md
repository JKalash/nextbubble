# Apple identity and paid access

The hosted service can run with Sign in with Apple alone. Leave `APPLE_PRODUCT_ID` unset for a free beta. All keys belong in the service's secret store. Mount files read-only, restrict access to the service identity and keep them outside the repository and app bundle.

The [free pilot image](Dockerfile) deliberately omits optional packages. It cannot verify purchases. Billing integration tests use a full installation with `npm ci --include=optional --ignore-scripts`. If a product is configured, startup requires Apple's server library. A separate reviewed billing build must include it. Version 3.1.0 still installs the deprecated jsrsasign 11.1.5 dependency. Reassess the library and scan that build before enabling any sale.

## Sign in with Apple

| Variable | Value |
| --- | --- |
| `APPLE_BUNDLE_ID` | Native app identifier that has Sign in with Apple enabled, without the team prefix |
| `APPLE_TEAM_ID` | Developer team ID |
| `APPLE_SIGN_IN_KEY_ID` | Sign in with Apple key ID |
| `APPLE_SIGN_IN_KEY_FILE` | Path to its P-256 private key in Apple’s .p8 file |

Pass the challenge from `POST /v1/challenge` unchanged into the native authorization request's nonce. Return the original challenge and authorization code to `POST /v1/sign-in`. Use a new challenge for each attempt. The service consumes it once, [exchanges the code](https://developer.apple.com/documentation/signinwithapplerestapi/generate-and-validate-tokens), and [checks the identity token](https://developer.apple.com/documentation/signinwithapple/verifying-a-user) against Apple’s signing keys, issuer, native app ID, timestamps and nonce. It discards profile data.

Keep the service's master key stable and backed up. It protects the refresh token and derives the stable `appAccountToken` used only for purchase restoration. The free pilot omits that field from responses. The separate `accountID` identifies one lifetime of an account and scopes its device data. It changes when a deleted account is recreated, including on another device. A key change requires migration planning. Deleting the hosted account queues [revocation of the stored Apple token](https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple). Customers manage their App Store subscriptions separately.

## Account deletion and delayed revocation

An unexpired session can request deletion even when its daily Apple check is overdue. The service locks the account, rechecks the bearer against the live session and atomically erases the account, sessions, purchase link and per-account usage. A failed transfer to the revocation queue rolls back deletion. Global budget totals remain. HTTP success confirms the local transaction. Device cleanup and backup retention have separate lifetimes.

The service moves only the encrypted refresh token and keyed Apple subject digest into `pending_revocations`, plus the queue time, retry time and attempt number. The digest authenticates the ciphertext and prevents a new login for the same subject racing an old revocation. A new login can receive HTTP 503 until the queue entry clears. Retry with a fresh challenge and authorization code.

The first Apple request runs after commit, outside the connection pool. Each process also checks on startup and every 30 seconds. It claims up to four due rows using PostgreSQL leases. Failed delivery or acknowledgement leaves the job for another try after one minute. The interval doubles up to one hour. Success or a token-specific `invalid_grant` or `invalid_token` rejection clears the matching attempt. A client credential failure stays queued. A lost acknowledgement can cause duplicate revocation calls.

Retries stop after seven days. The next sweep after the lease ends deletes the remaining encrypted record, even if Apple has not confirmed revocation. Service downtime can delay cleanup. Backups and archived transaction logs can retain older records beyond cleanup. Review these limits with the privacy owner and disclose them before a pilot.

Monitor the aggregate `apple_revocation_deferred`, `apple_revocation_completed` and `apple_revocation_expired` counters. Completion counts cover retries. Investigate sustained deferrals, any expiry and any queue availability error. Check Apple client credentials, connectivity, database permissions and master key binding without exporting grants. Resolve persistent failures before expiry and escalate unconfirmed revocations to the owner. These signals have no configured notification destination yet.

## External account changes

Register the service's public HTTPS endpoint `/v1/apple-events` for [Sign in with Apple server notifications](https://developer.apple.com/documentation/signinwithapple/processing-changes-for-sign-in-with-apple-accounts). Preserve the JSON body through the ingress. Require TLS and restrict request size and rate. This endpoint receives identity events only.

The adapter verifies the Apple signature, issuer, app audience, issue time and event ID. The local acceptance window is seven days with 30 seconds of clock tolerance. Use the event timestamp to protect newer sign-ins from delayed notifications. Handle duplicates idempotently. The adapter returns `consent-revoked` for withdrawn authorization and normalizes both `account-deleted` and the [earlier spelling](https://developer.apple.com/videos/play/wwdc2022/10122/?time=801) to `account-delete`. It ignores email relay events.

When key lookup fails because the endpoint is unavailable, the service returns HTTP 503 without applying an event. Redelivering the signed payload within the acceptance window permits verification after service recovers. A token with an unknown key in a valid key set, a bad signature or an incorrect audience still receives HTTP 401. Verify the actual delivery and retry behavior before relying on notifications. The private pilot has no public notification endpoint.

Apply the current [schema](schema.sql) to an existing deployment before routing Apple events to this release. A verified revocation ends sessions issued through its event time. If the person has already signed in again, that later authorization survives. Older releases did not record issue times, so a verified revocation also ends any undated sessions for the affected account. Reapplying the schema leaves those dates unknown.

If the daily check is overdue, live requests wait for a verified identity. An interrupted response, unreadable signing keys, an invalid identity signature or an [Apple client configuration error](https://developer.apple.com/documentation/technotes/tn3107-resolving-sign-in-with-apple-response-errors) leaves the check overdue. A request still awaiting verification receives HTTP 503. It cannot reach the model or reserve allowance. Existing sessions keep their original expiry. Check Apple connectivity and signing credentials if 503s persist. A new sign-in attempt always needs a new challenge and code, even after an outage.

For refresh, the adapter returns a verified subject or returns `null` on an explicit HTTP 400 `invalid_grant` or `invalid_token` response. Every other failure throws. An explicit rejection or a verified different subject terminates sessions for that unchanged grant. An exception cannot do that. On a subsequent request the service checks the overdue grant again. A successful check lets the person retry using the same login and consent.

The daily identity check shares one request across concurrent calls within a service instance. Separate replicas may contact Apple concurrently. A result can change only the same, still-due grant. The API checks the session again after verification and before delivering a reply. For translations it checks before forwarding each new batch of decoded provider data, including a separate completion marker. Consecutive frames written synchronously share one check. Resuming after client backpressure requires another check. If a check fails after delivery starts, the service drops the connection without a success marker and refunds the interrupted translation where the account still exists. The global request still counts. Signing out cannot recall provider input or bytes already authorized or in transit.

## StoreKit

The private EU pilot excludes StoreKit at compile time. Keep `NEXTBUBBLE_SALES` undefined and all `APPLE_STORE_*` and `APPLE_PRODUCT_ID` variables absent. The following instructions apply to a separately approved StoreKit build only. A future subscription build requires the Swift compilation condition `NEXTBUBBLE_SALES` as well as a server product. The free pilot manifest excludes purchase history. Before building for paid access, update the privacy manifest and disclosures for purchase verification using [Apple’s privacy manifest reference](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests). Review the separate subscription build before distributing it.

Use a separate database, service and bundle configuration for subscription testing. Never accept Sandbox purchases on the paid production service. Restrict key access to the applicable App Store Connect account. Configure one auto-renewable subscription with Family Sharing off.

| Variable | Value |
| --- | --- |
| `APPLE_PRODUCT_ID` | Exact auto-renewable product ID in App Store Connect |
| `APPLE_STORE_ENVIRONMENT` | `Sandbox` for staging or `Production` for paid use |
| `APPLE_STORE_APP_ID` | Numeric App Store app ID, required for Production |
| `APPLE_STORE_ISSUER_ID` | App Store Connect issuer ID |
| `APPLE_STORE_KEY_ID` | In-App Purchase key ID |
| `APPLE_STORE_KEY_FILE` | Path to its distinct .p8 file |
| `APPLE_ROOT_CA_FILES` | Comma-separated paths to trusted DER root certificates for Apple’s signing chains. Obtain and verify them from [Apple PKI](https://www.apple.com/certificateauthority/). |

Use the server’s `appAccountToken` field as StoreKit’s [app account token](https://developer.apple.com/documentation/appstoreserverapi/appaccounttoken). Submit the signed transaction JWS to `POST /v1/subscription`. The service checks the certificate chain with online revocation checks, verifies the purchase and queries [current subscription status](https://developer.apple.com/documentation/appstoreserverapi/get-all-subscription-statuses). Both transactions must match the configured product, bundle, environment, account and original purchase. The [status](https://developer.apple.com/documentation/appstoreserverapi/status) must be active or within a signed billing grace period to grant access. Preserve the original transaction ID for server-side checks. An adapter failure grants no new time.

## Overlapping verification

A manual restore and an automatic status check can run on different workers for the same account. Each obtains a number from PostgreSQL before contacting Apple. The database connection is released during verification. The latest successfully applied number determines which results may update that account. The database timestamp at the start of the check sets the freshness of the cached grant. A failed check advances only the attempt number. Deletion invalidates all outstanding attempts.

A poll applies only to the original purchase it checked. If a delayed restore reports active time after a different inactive purchase was recorded, the service verifies the proof again before granting time. A second conflict returns HTTP 503 so the app can retry the unfinished transaction later. This orders requests across service instances. It cannot detect a change that Apple has yet to report.

## Local subscription rehearsal

With the service dependencies installed and a disposable simulator running, use `bash Service/check.sh "$DEVICE" --billing-only` from the repository root. It runs the [purchase, renewal, restore and refund test](../Tests/BillingContractTests.swift) with an isolated Xcode catalogue, PostgreSQL and a temporary loopback port. Normal `bash Service/check.sh "$DEVICE"` includes this test. Run `bash scripts/check-billing.sh "$DEVICE"` separately for transient errors, mismatched logins, interrupted delivery and duplicate checks.

The automated lifecycle test uses `SKTestSession.buyProduct` at checkout. It exercises the app's account selection, eligibility, delivery and restore logic. A second tap must reuse the entitlement without opening another checkout. The system purchase sheet, payment authorization and signed Sandbox transactions still require an Apple Sandbox run. A simulator prompt for an Apple Account is a test failure. Never enter credentials for this rehearsal.

In the sales build, a temporary verification failure leaves the purchase unfinished. The app retries the same proof after waits of 3, 15 and 60 seconds while it can run. A later foreground check, account refresh or explicit restore can recover unfinished deliveries. The retry never starts a purchase. Switching logins prevents the old task from submitting a receipt for the new session.

The Xcode adapter is confined to the test process and excluded from the service image. It checks simulated product and account fields without establishing Apple certificate trust. Use [Apple’s StoreKit test session](https://developer.apple.com/documentation/storekittest/sktestsession) only in the isolated simulator. Do not configure production or staging with the test transport.

## Verification before release

From `Service`, run `node --test apple.test.mjs` after installing the locked dependencies. Tests use synthetic signatures and mock Apple network responses and certificate trust. They do not prove that live signing, account configuration, server connectivity or App Review purchases work.

Before inviting testers, verify sign-in, a repeat sign-in, a refused or expired challenge, revocation and account deletion on a device. Check how externally revoked Sign in with Apple grants terminate existing sessions. Before enabling sales, exercise a staging purchase, renewal, billing grace, refund, restore after reinstall and restore after account deletion. Confirm a second account cannot restore the first account's purchase and validate the App Review purchase path with Apple. Monitor refresh failures and ensure the service can reach Apple’s token, key, certificate status and StoreKit endpoints. Exclude codes, tokens, receipts, chat content, URL paths containing transaction IDs and Apple response bodies from logs and traces.
