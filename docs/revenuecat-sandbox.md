# NextBubble purchase QA

Internal testing only. An isolated Frankfurt sandbox is deployed. Sales remain disabled. The [offer proposal](subscriptions.md) is a hypothesis. The companion controls are temporary for testing. Claude Design owns the visual exploration.

## Upgrading an existing sandbox

Reapply the idempotent [sandbox schema](../Service/revenuecat.sql) before starting service revisions from `230d1f2`. Startup checks for the new nullable `rc_access.renewal_retry_until` column. An auto-renewing period missing from the provider immediately after expiry loses access. For the first minute after that expiry, new status requests can recheck at 15-second intervals and simultaneous requests share verification. This window never extends the original grant. A manual status check can confirm the renewal immediately. If the provider still has no new period, the original one-minute deadline stays in place. During that gap the server reports verification pending, withholds Pro access and prevents another checkout. A webhook reconciliation supersedes the pending state. A subscription already known to have renewal turned off gets no retry window.

Local verification on 17 December used synthetic purchases, two HTTP workers and a temporary PostgreSQL database. Before the fix a manual check dropped the pending flag during the provider delay. The revised test verifies the original deadline, zero Pro-only allowance, suppression of another checkout and recovery on the second session. It also checks manual and automatic expiry, cancelled renewal and a superseding webhook. All 195 service tests passed with no skips. Verify propagation in the deployed sandbox separately.

## Optional subscription-only rehearsal

Use the Fastlane `purchase_qa` lane for the internal trial-first introduction (`--trial-first`). Welcome → one practice reply → See Pro plans → Apple sign-in → verified offering → purchase or decline → keyboard setup. The return from Settings opens a real verification field. Only a verified subscriber can opt in to live help during this introduction. A declined offer leaves ordinary typing available. The app can show a labelled sample when sponsorship is unavailable.

In App Store Connect, review both localizations, prices and availability, the subscription group localization and each review screenshot. Set a one-week introductory free trial separately on each product for the intended territories. In RevenueCat check that both Apple products grant nextbubble_pro and attach to the current default monthly and annual packages. Avoid using Test Store rows as evidence. Run the Apple catalogue check below before signing. An unsigned build does not verify the storefront, webhook or App Attest.


In an isolated QA deployment only, `NB_QA_PRO_REQUIRED=1` requires `NB_BILLING=revenuecat-sandbox` and `NB_STAGE=global`. Unset it for the ordinary free allowance. Keep all replicas consistent. Use a separate QA database and app session for each comparison. A previously cached account needs a refresh to see a changed policy.

An account snapshot includes `proRequired: true` in this mode. An inactive account gets zero caps and no daily reset promise. An unverified purchase can be rechecked or restored. A missing grant returns `403 pro_required` and a verification outage returns `503 allowance_unverified` before an AI reservation. Verified trials, grace and paid periods use Pro limits. Subscription cancellation keeps access to the verified period end. The keyboard blocks known inactive and expired requests locally and leaves typing available. When the stored proof of a subscription goes stale, the keyboard makes a bodyless account check before uploading a draft, a conversation or examples. Concurrent translation and reply requests share the lookup. New proof stays in process memory until the server deadline. It cannot replace credentials or overwrite the companion’s account. A negative result throttles automatic status checks for 15 seconds. If the matching account instead reports pending verification, keep Retry available during that interval. Retrying early returns the same delay message without another lookup. After the interval an explicit retry can check again. No timer resends a draft. Inactive and mismatched accounts cannot use that retry path. If the device has never seen an active subscription or the service has already confirmed a lapse, use Check purchase status in Account to recover purchases made elsewhere. The service remains the authority for revocations between device refreshes.

The local simulator checks use invented prices and accounts. This setting does not configure introductory offers in Apple, enable production transactions, activate sponsored practice or change the public beta. No production rollout is approved.

### Partial storefronts and savings

The trial-first sheet can show just one plan when RevenueCat returns only one package. The server still has to confirm both configured SKUs. The available package must match its expected slot and pass a fresh StoreKit check before display and again before payment. Conflicting package currencies or groups block the offering. The comparison build without independent display verification requires the paired catalogue. Restore does not depend on either package being for sale.

Show the annual saving only when both displayed offers support the comparison. Before buying a discounted annual plan, check the monthly price again against RevenueCat and StoreKit as well as the selected yearly terms. If the monthly reference disappears or changes, reload the plans before proceeding. Never switch the user's choice automatically.

## First dashboard check

Create a separate **NextBubble QA** project. In [API keys](https://www.revenuecat.com/docs/projects/authentication), create a project secret V2 key with only [Products read](https://www.revenuecat.com/docs/api-v2/product) and [Subscriptions read](https://www.revenuecat.com/docs/api-v2/customer/resources). The permission identifiers are `project_configuration:products:read` and `customer_information:subscriptions:read`. Keep the key in a password manager. Skip developer keys and all write permissions. A public iOS SDK key serves a different purpose.

From a private Mac Terminal in the checkout run `python3 -I scripts/check-revenuecat.py`. Supply the project ID, then the secret in the hidden prompt. This makes one read-only HTTPS call to list up to 100 products. It saves no credentials and queries no customers. Output includes only product metadata and check results. No products is a valid starting state. This check cannot prove the key’s subscription permissions or that Apple accepts a purchase.

For a deeper read-only check, run `python3 -I scripts/check-revenuecat.py --apple` with a QA key scoped to **read** Apps, Entitlements, Offerings and Packages. No customer or write permissions are needed. This checks the [RevenueCat v2 catalogue](https://www.revenuecat.com/docs/api-v2) for the Apple bundle, both Apple credential flags, exact subscription IDs, durations, Pro entitlement and current default monthly and annual package mappings. A Test Store mapping alone fails. The script refuses incomplete pages. Confirm Apple metadata and actual sandbox transactions independently. No secrets in command arguments or chat.

## App identity

Use the [existing NextBubble record](https://appstoreconnect.apple.com/apps/6846670555) for launch. Verify that the Apple app in RevenueCat uses `com.jkalash.nextbubble`. The identifiers in revenuecat-sandbox.yml and the inspection script below are local simulator fixtures. Keep them synthetic. Use a separate signed configuration for any approved Apple rehearsal. See [the upgrade checklist](testflight.md#hosted-upgrade-rehearsal) before distributing a build.

Configure [Apple credentials](https://www.revenuecat.com/docs/service-credentials/itunesconnect-app-specific-shared-secret/in-app-purchase-key-configuration) directly in RevenueCat. Keep Apple private keys out of Git and chat. Reuse **NextBubble Pro** with lookup key `nextbubble_pro`. The server uses its internal REST API identifier, beginning with `entl`. Keep that identifier out of the committed configuration. The service’s existing `plus` field carries the Pro daily limits.

### Test Store and Apple products

On 13 December the owner verified product read access and showed Test Store mappings for `monthly`, `yearly` and `lifetime` under both NextBubble Pro and the `default` offering. The owner also reported creating the Apple app in RevenueCat and one subscription group with two subscriptions in App Store Connect. The later Products screen showed both subscriptions under NextBubble (App Store), with Attach still available. After key setup the owner reported Apple’s MISSING_METADATA status. This indicates a product check returned a status. Verify both IDs, credential types, entitlement links and the current offering separately before relying on them.

1. In [App Store Connect](https://developer.apple.com/help/app-store-connect/manage-subscriptions/offer-auto-renewable-subscriptions/), reuse the existing group. Check that the monthly and annual products have the same access level. Copy each exact Product ID, including case. [Apple sandbox testing](https://developer.apple.com/documentation/storekit/testing-in-app-purchases-with-sandbox) requires a reference name, product ID, localized name and price. Keep availability, any further price changes and submission pending owner approval. Product checks use the [App Store Connect API key](https://www.revenuecat.com/docs/service-credentials/itunesconnect-app-specific-shared-secret/app-store-connect-api-key-configuration). Purchase verification needs the separate In-App Purchase key.
2. In [Product catalog → Products](https://www.revenuecat.com/docs/offerings/products-overview), choose **+ New → Import Products** and select both Apple subscriptions. If unavailable, choose **+ New product** for each one, pick the Apple app and enter the exact Apple Product ID. Attach both to NextBubble Pro. In `default`, add monthly to `$rc_monthly` and annual to `$rc_annual` alongside their existing Test Store entries. Leave Lifetime exclusive to Test Store. Check which [offering](https://www.revenuecat.com/docs/offerings/overview) is current before changing anything.
3. Repeat the local catalogue check. Match the Apple app ID to the dashboard and check that both Apple rows share it. Use only those Apple product IDs and store identifiers for the sandbox service and the corresponding public iOS SDK key for the companion. A product listing alone cannot verify entitlement links, an active offering, Apple login, trial eligibility, delivery, renewal or refund behavior.
4. Keep Test Store app IDs, product IDs and `test_` keys out of the Apple build. The sandbox service accepts App Store subscriptions only. Before accepting any production customer, review the project boundary, webhook and deletion policy. A sandbox deletion could affect the same customer in production.

## Purchase data disclosure

The sandbox uses a random ID that the service can associate with a signed-in account. Its companion manifest declares linked user IDs and purchase history for app functionality and analytics. The pinned SDK also includes a generic manifest. Check [RevenueCat’s disclosure guide](https://www.revenuecat.com/docs/platform-resources/apple-platform-resources/apple-app-privacy) and [Apple’s privacy definitions](https://developer.apple.com/app-store/app-privacy-details/) against the actual configuration before distribution. Confirm the combined Xcode privacy report, notice, dashboard analytics and App Store Connect answers separately. The free app and extensions have no purchase history declaration.

## Reproduce without a charge

Use a disposable source copy on a Mac with Xcode, XcodeGen, Node 24, PostgreSQL 17 and OpenSSL 3. SwiftPM needs the [pinned SDK](https://github.com/RevenueCat/purchases-ios/releases/tag/5.102.3). No working key, signing identity, vendor account or device is needed for these checks.

```sh
npm ci --prefix Service --ignore-scripts
bash Service/check.sh
bash Service/smoke.sh
python3 scripts/test-release.py
python3 -I scripts/test-revenuecat.py
bash scripts/check-sandbox-offers.sh
out="$(mktemp -d)"
xcodegen generate --spec revenuecat-sandbox.yml
lock=NextBubblePurchaseQA.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
mkdir -p "$(dirname "$lock")"
cp Config/PurchaseQA.resolved "$lock"
xcodebuild -quiet -project NextBubblePurchaseQA.xcodeproj -scheme NextBubble \
  -configuration Release -onlyUsePackageVersionsFromResolvedFile -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$out" CODE_SIGNING_ALLOWED=NO \
  NEXTBUBBLE_RC_PUBLIC_KEY=appl_synthetic NEXTBUBBLE_RC_MONTHLY_SKU=test.month \
  NEXTBUBBLE_RC_ANNUAL_SKU=test.year build
python3 scripts/check-purchase-qa.py --fixture "$out/Build/Products/Release-iphonesimulator/NextBubble.app"
```

The simulator fixture checks linkage and configuration only. A verified Apple sandbox app transaction matching the bundle is required before SDK startup. A local StoreKit configuration or a production receipt cannot start checkout. The pilot archive check rejects this app. Keep the existing free TestFlight build and its [temporary tester grants](subscriptions.md#granting-free-private-pilot-access) separate.

With a dedicated simulator available, run `PURCHASE_QA_ONLY=1 bash scripts/check-companion.sh "$SIMULATOR_UDID"`. This builds the purchase companion and exercises status and recovery against fictional service responses. It never opens the checkout or a real subscription sheet.

## Local internal export after signing approval

The purchase helper builds only the existing NextBubble identity from a clean copy of the reviewed HEAD commit. The [personal upload script](testflight.md) cannot produce this build. Before running, confirm the Apple app, product IDs, [credentials](https://www.revenuecat.com/docs/projects/connect-a-store), working QA service, signing assets and privacy notice. Verify the exact store IDs with Apple. A yearly product can end in `.yearly` even though its package and build setting are called annual.

With the Apple app’s public SDK key in `NEXTBUBBLE_RC_PUBLIC_KEY` and the following reviewed values in the environment, run from that checkout. Never put a server key in the build. Choose a new output directory outside the checkout.

```sh
python3 -I scripts/archive-purchase-qa.py --trial-first \
  --revision "$REVIEWED_SHA" --build "$BUILD_NUMBER" --team "$APPLE_TEAM_ID" \
  --service-host "$QA_HOST" --privacy-url "$NOTICE_URL" \
  --monthly-sku "$MONTHLY_SKU" --annual-sku "$ANNUAL_SKU" --output "$NEW_OUTPUT"
```

The helper requests a local internal-only TestFlight export, then checks the IPA’s app and both extensions. It checks signatures, identity, shared Keychain, host, price-independent product mapping, SDK key fingerprint, privacy declarations and absence of inherited telemetry settings. It never requests provisioning updates or uploads. Treat any output from a failed run as unverified. A passing export still requires a separate distribution decision and [device checks](onboarding-device-check.md). Keep real sales off.

From `208c59f`, the inspector also checks the signed companion’s `NBTrialFirst` against the requested mode. Include `--trial-first` when manually rechecking that variant with `check-purchase-qa.py --signed`. A successful purchase export writes `purchase-qa.json` alongside the Export directory. Match its `internal-purchase-qa` channel, build, revision, host, practice host, trial mode, products and IPA SHA-256 to the planned test before installation or distribution. It contains the public SDK key fingerprint only. Keep the external free beta’s `verified.json` separate. Neither record proves a successful transaction.

## Isolated configuration after approval

1. Use the reviewed Apple identity for sign-in and keep the QA host, credentials and empty database isolated from both production and the free pilot. Keep inference data fictional. The sandbox uses the global service mode. It is outside the private EU pilot. Keep the private service and its container allowlist unchanged.
2. Apply Service/schema.sql, Service/revenuecat.sql and Deployment/runtime.sql as owner. Reapply the idempotent Service/revenuecat.sql before updating an existing QA server to add the checking flag. An old schema fails the startup check. Run `GRANT SELECT, INSERT, UPDATE, DELETE ON rc_access, rc_events, rc_erasures TO nb_runtime` and `GRANT SELECT, UPDATE ON rc_limits TO nb_runtime` in the QA database only. Use the restricted runtime role. The initial binding pins the service identity, project, app, entitlement and product mapping.
3. Run the normal source entry point `node Service/server.mjs` with its Apple sign-in, TLS, master key, request cap and service settings. Set `NB_STAGE=global` and `NB_BILLING=revenuecat-sandbox`. Omit Apple Store billing variables, private pilot ingress flags and sponsored practice. Use the following server variables with the `REVENUECAT_` prefix.

| Suffix | Value |
| --- | --- |
| PROJECT_ID, APP_ID, ENTITLEMENT_ID | Internal identifiers for the isolated project, app and entitlement |
| MONTHLY_PRODUCT_ID, ANNUAL_PRODUCT_ID | Internal RevenueCat product IDs |
| MONTHLY_SKU, ANNUAL_SKU | Corresponding Apple product identifiers |
| SECRET_KEY | Private v2 key with [customer subscription](https://www.revenuecat.com/docs/api-v2/customer/resources) and [product](https://www.revenuecat.com/docs/api-v2/product) read permissions |
| CUSTOMER_RPM | Optional customer ceiling from 1 through 24,000 requests per minute. Leave unset for the default 480. Increasing this setting alone cannot enable extra capacity. |
| WEBHOOK_SECRET | Independent random value, e.g. 32 bytes encoded as hex |

4. Configure the [webhook](https://www.revenuecat.com/docs/integrations/webhooks) only after dedicated ingress is approved. Forward only sandbox events for this app to POST /v1/revenuecat-events with an Authorization header containing Bearer followed by a space and the webhook secret. Keep headers and payloads out of logs. Never expose the private inference API.
5. The QA app needs a matching service host, public privacy URL, allowance and app identity. Use the three build settings in the fixture above with the app’s public iOS SDK key and actual SKUs. Configure one current offering with monthly and annual packages in the same subscription group, no Family Sharing or installments. Both plans support a one-week introductory free trial, once per Apple subscription group. Unknown eligibility hides that offer. Immediately before RevenueCat checkout the QA app requests the product separately from StoreKit. It blocks changes in price, currency, group, period or trial terms. StoreKit may still cache data. Confirm the system payment sheet in a real sandbox session.

The companion records a device-only, account-scoped Keychain marker before payment. Apple cancellation, a verified grant or explicit recovery after a fresh inactive check can clear it. A free snapshot by itself leaves approval pending. Opening the account or returning to it rechecks the status. Restore stays manual. Erasing conversations preserves the marker. Confirming account deletion removes it. The marker gives no access and cannot coordinate pending requests between devices.

## Access and remaining evidence

The app associates a [random customer ID](https://www.revenuecat.com/docs/customers/identifying-customers) with the signed-in profile. The server verifies ownership and period independently. An authenticated POST /v1/billing/connect returns the opaque customer ID, both approved SKUs, daily limits and whether a previous purchase needs reconciliation. The app checks these limits and products before showing offers and before payment. It blocks a downgrade, an unchanged free allowance or a known prior purchase. Restore does not depend on today’s offer. An authenticated POST /v1/billing/refresh takes an empty JSON object. Webhooks trigger a new lookup. Completed event digests expire after seven days. Account checks refresh previously verified subscriptions after two minutes or at expiry, with a 15-second cooldown.

If another device buys after sign-in, the sandbox app checks the existing purchase when the server reports it during offer loading or immediately before payment. It closes the offer and requests verification once. A failed check keeps checkout hidden in that view. Use **Check purchase status** to retry. An inactive result permits a fresh choice, never an automatic retry of the original purchase. Restore remains a separate user action. A new visit still checks the server before payment.

For the two-device rehearsal, open an offer on one device, complete a sandbox purchase on the other with the same NextBubble profile, and wait for server confirmation. On the first device tap the displayed offer. Verify access updates without another Apple payment sheet. The simulator exercises the app's response to a known purchase using fixtures. It cannot verify delivery time or prevent a race before the server learns of the transaction.

For keyboard assistance the service checks the requested tool’s allowance first. A valid grant covers the request during a background refresh. If proof is stale but the free allowance covers that tool, the service uses it immediately without starting a customer lookup. If only a successful check could cover the request, the server releases the account lock before verification. Concurrent requests for the same profile can wait for one in-progress check across workers for up to eight seconds. A new reservation rechecks login, quota, current period and verification age. No allowance is held while waiting. A completed failure clears the in-progress flag without extending access or bypassing the cooldown. Reservation checks both deadlines and shutdown drains outstanding verifications. Verification expires after five minutes at most and never extends past the verified period. A failed check can temporarily show free limits. Restore is user initiated.

The dedicated key requires one shared database across all QA workers. Each page and catalogue request consumes a slot. By default the customer budget refills at 400 calls per minute with a burst of 60. The product budget refills at 48 with a burst of 10. All workers share one schedule per domain. At default capacity, background checks may use the first 6 customer slots, required checks and the separate erasure worker can use up to 24, and explicit restores and webhooks up to 60. These limits overlap. Catalogue limits are 2, 4 and 10 respectively. A routine check skips the last 15 seconds of a valid grant so its cooldown cannot block verification at expiry. A 429 pauses the affected domain on all replicas for the provider's Retry-After interval. See the [provider defaults](https://www.revenuecat.com/docs/api-v2-spec). Do not share that key across independent deployments.

Account reads return current proof immediately with its original deadline. A discretionary recheck runs in the background, so a change to renewal status can appear on the next read. Pending verification still waits for reconciliation. Explicit purchase and restore checks still wait for the provider. The local two-worker regression holds a recheck open, verifies the same deadline on both workers, then releases a refund and checks that shutdown drains it and removes access. All 194 service checks passed with local PostgreSQL on 17 December.

One required subscription lookup per worker can wait for one refill after a local refusal (spacing plus 5 ms, up to 155 ms). It must reserve again against the shared schedule before contacting RevenueCat. Cancellation stops the wait. This does not retry HTTP failures or change the verification deadline. Background, interactive, erasure and catalogue calls do not queue.

Local synthetic PostgreSQL run on 17 December with 32 concurrent requests and the default customer ceiling: 10,000/10,000 served with current proof (43 ms p95), 62/10,000 served with simultaneously stale proof (9,938 deferred, 30 ms p95 including refusals). Provider and model calls were simulated. This only covers brief contention. Synchronized recovery remains a paid rollout blocker.

Each worker starts at the lower of the operator ceiling and 480. Higher throughput requires a successful customer response with a higher [current limit](https://www.revenuecat.com/docs/api-v2-spec) within the previous minute. Workers reuse an ordinary first request for this check. A response without the header or a 429 drops the higher limit. Within a running worker, a limit below 480 persists across header loss, expiry and throttling until a successful customer response supplies a valid replacement. A 429 can lower this limit further. Set the operator ceiling on every replica to the verified budget so restarts and new workers also respect a lower quota. The database enforces shared spacing of at least 72 seconds divided by the effective requests per minute, rounded up to whole milliseconds. Background, required and interactive customer bursts are capped at 64, 128 and 256 respectively. Concurrent catalogue misses for the same product on one worker share one read. Customer responses remain separate.

An outage can temporarily reduce access to free limits. A previously verified subscription with an unresolved refresh prevents new offers until the account can be checked. These limits protect the test project against overload. 10,000 simultaneously active subscribers at a two-minute refresh interval could need 5,000 customer reads per minute before retries or pagination. A public release needs capacity based on actual subscriber activity and a verified renewal and revocation strategy.

Before any rollout, confirm the vendor schema, effective rate limits and latency against a real test project. The general 10,000-account load test uses synthetic providers and does not size RevenueCat. Verify purchase, cancellation, pending approval, renewal, grace, billing retry, refund, restore after reinstall, second device, account switch, transfer policy and deletion with a sandbox tester. Check the [subscription lifecycle](https://www.revenuecat.com/docs/api-v2/subscription-data-model) against the actual responses. Validate Apple sign-in, entitlements and privacy disclosures on a signed build.

The [pinned SDK’s HTTP headers](https://github.com/RevenueCat/purchases-ios/blob/5.102.3/Sources/Networking/HTTPClient/HTTPClient.swift#L113-L148) include the vendor device identifier when available, device and app details, locales and storefront even with automatic advertising identifier collection disabled. Keep remote diagnostics overrides off. The initialized SDK can sync purchases for the previous customer after sign-out while the process runs. The adapter invalidates checkout and switches directly to the new signed-in ID at the next explicit connection.

Account deletion removes the local server mapping. RevenueCat test records can persist. Confirm provider deletion and retention, sign-out behavior of the configured SDK and restoration after account recreation before using customer data. Direct StoreKit subscribers need a recovery plan before any migration. No production billing mode or approved paid offer exists in this adapter.

## Sandbox account erasure

The web process retains its read-only RevenueCat key. A signed-in person's first SDK connection requires a matching account from POST /v1/billing/connect before SDK startup. A server verification also marks a possible provider connection. Newly created profiles that never use billing leave no provider cleanup job. Treat earlier QA profiles as potentially connected during migration.

Both explicit deletion and verified Apple account revocation remove the billing mapping in the account transaction. For a connected profile the database also receives a sealed customer UUID, random job ID, state, attempt count and timestamps. The encryption context binds the job to its project and app. Removing the account fails atomically if its queue write fails. A new sign-in after removal uses a fresh customer ID. Neither signing out nor withdrawing permission to send live replies requests deletion.

**Keep the separate worker off until expressly approved.** RevenueCat [deletion affects a customer across environments](https://www.revenuecat.com/docs/dashboard-and-metrics/customer-profile). Only an isolated QA project with disposable testers qualifies. Before activation verify project exclusivity, administrative access, credentials, rate limits, privacy disclosures, retention and incident handling. Never run on a restored database without reconciling its jobs against the current service. Keep the key used by the local catalogue checker read-only.

For an approved rehearsal only, give a separate process the QA database and binding configuration, with a different project key in a restricted file mounted at the absolute path specified by `NB_QA_ERASURE_KEY_FILE`. The [customer API](https://www.revenuecat.com/docs/api-v2/customer) needs customer read/write and the [production history checks](https://www.revenuecat.com/docs/api-v2/customer/resources) need subscription and purchase read access. The HTTP process refuses this file setting. Run `node Service/erase-qa.mjs --erase-isolated-qa <approved-project-id>` as an isolated scheduled job. The explicit ID must match both the environment and existing database binding. The worker takes up to four due jobs per run, claims a lease, then makes any provider calls outside the database transaction. A lower customer ceiling reduces the batch size to fit up to five calls per job. If a single job exceeds the burst, the worker spaces its calls and still checks the shared budget each time. Insufficient capacity or a ten-second provider timeout defers the job. At very low rates the checks may never complete within that deadline. Verify the configured limit before activation.

- Check the exact project, customer, aliases and production history before requesting deletion. A conflicting identity, linked alias or production purchase holds the job for operator review. Do not retry a held job automatically.
- Treat a deletion acknowledgement as pending. Verify later using a structured customer-missing response and an empty successful project search. Retries back off from one minute to an hour. No customer ID appears in worker output.
- Monitor aggregate worker results. Exit status 1 means a worker failure. Status 2 means held or deferred work. Investigate held records, persistent backlog or any `billing_erasure_expired` count. The running service cleans up unresolved sealed IDs after seven days once the retry lease ends. Downtime can delay cleanup. Expiration leaves vendor erasure unconfirmed.
- The provider cannot lock alias changes during a check and deletion. The SDK may recreate a customer after sign-out. Verify both behaviors, test retained backups separately and verify that an Apple subscription can be managed after account deletion before any real-user rollout.

## Paired translation and reply recovery

Run `BILLING_PAIRED_BENCH=1 bash Service/check.sh` separately. The manual [Swift checks workflow](../.github/workflows/checks.yml) includes this run in the service job. The test issues 100 pairs per second for 100 seconds across two local workers, with up to 32 pairs in flight. All 10,000 synthetic accounts have stale verification. For 9,500, both tools still have a free use. For 250 only translation has one. The other 250 need Pro for both. The fixture uses one free use per tool to reach these boundaries quickly. The mix is a stress input, not a conversion estimate.

For new paired runs, `scheduledToReadyP95ms` measures each complete pair from its planned arrival until both response bodies pass validation. It includes client queue time. `readyWithin2s` counts complete pairs meeting the two-second target out of all 10,000 scheduled arrivals. `partialPairs` received one usable response and `missingPairs` received neither. Compare both counts against actual database settlements. The separate covered and recheck timings start at dispatch and include unsuccessful responses. Earlier figures below use that older dispatch-based measurement.

The same workload ran before and after the reservation change. Both runs used synthetic 100 ms customer reads, simulated model results and a shared disposable PostgreSQL database per run. Both measured 1 ms p95 dispatch lag. One incomplete pair can account for two deferred requests.

| Service revision | Complete pairs | Deferred requests | Customer reads | New settled uses | Free pair p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `4d7fe2d` | 9,501 | 746 | 690 | 19,254 | 102 ms |
| `3881c6a` | 10,000 | 0 | 500 | 20,000 | 4 ms |

The earlier service failed the new test. With the fix, exactly the 500 accounts needing fresh proof were checked once each. Their pairs took 182 ms at p95. Every account settled one new translation and one new reply. The service budget also counted the 750 prior uses. This measures local billing and request handling. Real model time, provider limits and phone latency remain unverified. A separate [synchronized test](#synchronized-subscription-stress-test) still fails the availability goal.

## Background checks competing with replies

Run `BILLING_COMPETING_BENCH=1 bash Service/check.sh` separately. The [manual CI job](../.github/workflows/checks.yml) runs both paired scenarios. Keep the same 500 accounts needing new proof and 750 prior uses. The other 9,500 now have valid grants last verified 125 seconds ago, so every pair can trigger a background check. All calls use the same synthetic customer budget across two replicas. A complete pair means both a translation and a reply finished and settled.

| Service | Complete pairs | Required accounts checked | Total customer reads | Deferred requests | New settled uses |
| --- | ---: | ---: | ---: | ---: | ---: |
| `0b8d41b` | 9,502 | 2 / 500 | 690 | 747 | 19,253 |
| `73717d1` | 10,000 | 500 / 500 | 678 | 0 | 20,000 |

The original scheduling let background refreshes take nearly every slot. Reserving headroom for blocked requests brought the pair p95 to 183 ms for those needing proof and 4 ms for already covered accounts. Both figures include a local model stub. The new service passed all 185 checks in this run. There were 178 background reads, so many current grants could still need verification on a later visit. This 100-second run measures one visit per account. It cannot establish sustained capacity over multiple five-minute verification periods.

## Confirm customer capacity during purchase QA

Use the existing one-minute aggregate reports on a sandbox revision with capacity reporting. During a normal sandbox purchase or restore, compare the following fields across all workers. No extra customer requests are needed. Do not query a real customer for this check.

- `rc_limit_samples` counts usable customer limit headers. `rc_limit_min_rpm` and `rc_limit_max_rpm` are the lowest and highest advertised values, before applying `rc_ceiling_rpm` (the operator ceiling). Take the minimum across workers for planning. Do not add their limits. The [RevenueCat API reference](https://www.revenuecat.com/docs/api-v2) specifies separate rate limits by domain, so a successful product catalogue read cannot establish customer capacity.
- `rc_limit_unknown` counts successful list responses with missing or unusable limit headers. Missing samples leave capacity unconfirmed. A reported ceiling alone cannot establish throughput.
- `rc_customer_429` counts remote throttles. `rc_denied_background`, `rc_denied_required` and `rc_denied_interactive` count local reservation refusals, including during a shared pause. A required request that gets a slot on its one refill is not counted as refused. Individual pages count separately. Cross-check these with the assist counters below before drawing conclusions about user impact.

These fields are absent when there were no relevant events. Reports contain no headers, URLs, credentials or customer identifiers. A higher observed limit does not raise the configured ceiling. Repeat the load rehearsal with the verified budget and actual traffic distribution before increasing exposure.

## Measure the effect on keyboard requests

On purchase QA, sum the service's aggregate reports across workers over the same time range. `assist_verification_needed` counts assist requests which could not use a current grant or remaining free allowance and entered verification. `assist_verification_deferred` counts assist requests rejected with `allowance_unverified`. A translation and a suggested reply waiting for one lookup can count as two interrupted requests. An ordinary free use contributes to neither count. No user identifiers, subscription identifiers, chat content or new client events are included.

Check these alongside `subscription_refresh_failed`, which also covers background failures. A failed background check can cause zero interruptions. A cooldown can defer several requests after just one failed check. Reports reset each interval, so review a window long enough to include in-flight checks. These are counts of requests, never unique people or completed messages. Investigate deferrals before growing the pilot.

## Repeated paid sessions

### A day with 10,000 paid accounts

Run `BILLING_SESSIONS=1 BILLING_DAILY_BENCH=1 bash Service/check.sh` for this scenario alone alongside the standard suite. Leave `BILLING_CONFIRMED_BENCH` unset for 480 RPM. To repeat the identical day with a 50% higher synthetic ceiling and matching response headers, run `BILLING_SESSIONS=1 BILLING_DAILY_BENCH=1 BILLING_CONFIRMED_BENCH=1 bash Service/check.sh`. This is a fixed stress assumption. No user behavior was measured.

Each account has an active paid period, with stale verification at midnight. Each makes eight visits 90 seconds apart in each of three sessions. Session starts spread across the first eight hours, the next eight hours and the evening. In the evening, 2,500 starts concentrate between 19:00 and 19:15 while 7,500 spread from 16:00 to 23:40. Every tenth account also requests an explicit status refresh during the peak. Those 1,000 checks compete for the same key and are counted separately.

Local PostgreSQL results using the same service logic at `3d5d3dc` and the existing five-minute verification deadline

| Metric | 480 RPM simulated | 720 RPM simulated |
| --- | ---: | ---: |
| Visits without verified access | 1,025 / 240,000 (0.43%) | 0 / 240,000 |
| Accounts with at least one miss | 664 / 10,000 (6.64%) | 0 / 10,000 |
| Misses in the 15-minute peak | 923 / 14,976 (6.16%) | 0 / 14,976 |
| Misses outside that interval | 102 / 225,024 (0.045%) | 0 / 225,024 |
| Explicit refreshes completed | 1,000 / 1,000 | 1,000 / 1,000 |
| Required reads completed | 32,119 | 30,614 |
| Background reads completed / deferred | 84,217 / 6,866 | 88,290 / 2,755 |

Both runs passed 198 checks. The higher-capacity run requires zero affected accounts and zero refused explicit checks. At 720 RPM the same algorithm refills at 600 reads per minute. This is a candidate for provider capacity planning. It establishes neither a minimum nor the project's actual quota. Keep the default ceiling until capacity is confirmed and the pilot workload measured.

A deferred background read leaves valid proof usable. A missed visit lacks proof at that moment. The model omits the optional brief wait for a refill and assumes immediate single-page provider responses, no vendor outages and no webhook traffic. It measures neither user-visible latency nor failures of actual AI requests. Validate peak demand and manual refresh frequency in the pilot before choosing a quota. Do not extrapolate availability from the daily average.

### Single-session verification windows

Run `BILLING_SESSIONS=1 bash Service/check.sh` for the default scenarios. Add `BILLING_CONFIRMED_BENCH=1` for the separate 15-minute scenario with a synthetic 2,400 RPM header. This test never contacts RevenueCat. The setting does not raise a project quota.

Each local scenario starts 10,000 fictional paid accounts with expired verification but a paid period lasting another day. A fixed seed spreads first visits uniformly across the stated window. Each person returns seven more times, every 90 seconds. A miss means the database could not confirm access at that visit. The person still returns on schedule. “Affected” counts distinct accounts with any miss.

Baseline with 12 slots available to background checks

| Simulated RPM | Start window | Required reads | Background reads | First visits missed | Visits missed of 80,000 | Affected of 10,000 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 480 | 180 min | 10,000 | 30,000 | 0 | 0 | 0 |
| 480 | 60 min | 18,166 | 7,913 | 12 | 24 | 24 |
| 480 | 15 min | 9,839 | 372 | 6,813 | 46,650 | 8,123 |
| 2,400 | 15 min | 12,184 | 24,667 | 0 | 0 | 0 |

After reducing the background burst to six slots at the default rate

| Simulated RPM | Start window | Required reads | Background reads | First visits missed | Visits missed of 80,000 | Affected of 10,000 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 480 | 180 min | 10,000 | 30,000 | 0 | 0 | 0 |
| 480 | 60 min | 18,230 | 7,810 | 2 | 4 | 4 |
| 480 | 15 min | 9,839 | 360 | 6,813 | 46,650 | 8,123 |

At 480 RPM the shared schedule now leaves 18 slots for customers blocked on verification before reaching the same 24-slot required limit. The final 36 remain reserved for interactive work. The five-minute grant deadline, pause handling and refill rate are unchanged. More background checks are deferred, so an individual renewal or cancellation may be detected later within the existing window. The one-hour run reduced interruptions from 24 to 4. The 15-minute surge still blocks rollout. Even ignoring repeat visits, 10,000 stale accounts need at least one read each while only about 6,024 required reads fit in 15 minutes. Confirm higher throughput or redesign verification before admitting that workload. The elevated 2,400 RPM result above is historical.

Measured locally on 17 December. The fixture runs the service's PostgreSQL queries for claim, budget, verification and access with a virtual clock. It serializes visits and omits the short queue, HTTP, contention, other provider traffic, outages and model latency. Each accepted read returns a valid subscription immediately. These are sensitivity tests, not predictions of user behavior. Confirm real peak demand and provider capacity before paid rollout. Keep the synchronized recovery gate separate.

## Synchronized subscription stress test

Run `BILLING_BENCH=1 bash Service/check.sh` against disposable PostgreSQL. The opt-in test uses two independent HTTP servers, 32 clients in flight, 10,000 synthetic accounts, a simulated 100 ms RevenueCat read and a local inference stub. Each account gets one free reply and a maximum of three with Pro. It checks every response and settlement. Neither model time nor a real vendor quota is measured.

1. With an hour remaining on each paid period and a verification age of three minutes, every account can use the keyboard. The existing grant covers the request while a routine refresh runs in the background. Drain both workers before resetting the fixture.
2. Age every verification to six minutes with the free use spent. The same hour remains on the simulated period. Each request now needs new evidence to use Pro. The budget limits lookups across both workers. The other requests return a retryable allowance error and consume no inference or usage. This is a deliberate simultaneous recovery test. It is not typical daily behavior.

Both phases start with cold workers. The fixture omits embedded product details, forcing two catalogue reads per phase, one per worker. Repeat with `BILLING_BENCH=1 BILLING_CONFIRMED_BENCH=1 bash Service/check.sh` to simulate both the operator ceiling and a matching provider response of 24,000 requests per minute.

| Simulated limit | Valid requests served | Valid p95 | Background reads | Forced rechecks served | Deferred | Forced phase elapsed |
| --- | --- | --- | --- | --- | --- | --- |
| 480 | 10,000 | 38 ms | 62 | 51 | 9,949 | 4.2 s |
| 24,000 | 10,000 | 40 ms | 2,055 | 10,000 | 0 | 33.4 s |

Both runs passed 174 tests with no skips. With elevated capacity the forced phase measured 123 ms p95. The default run is quicker because it rejects most requests. The elevated result tests a hypothetical capacity. No vendor limit has been raised or confirmed. Timing varies by machine and provider.

After the paired-request fix, a repeat at the simulated default served 10,000 current grants at 37 ms p95 and 56 forced rechecks in 4.9 seconds. It deferred 9,944 requests. At the hypothetical higher limit, 10,000 forced rechecks succeeded in 33.5 seconds at 119 ms p95. Each final run passed all 184 tests, including the check that a refused request spends nothing.

**Public release gate.** At the current 400-per-minute refill, 10,000 individual reads need about 25 minutes even before competing traffic. With a five-minute deadline after each check, one default key cannot continuously reverify all 10,000 in time. Establish the peak paid population and recovery target, agree capacity with the provider and validate refresh scheduling, outage behavior and timely refund delivery under those limits. A different access lifetime would require an explicit review of revocation risk and webhook reliability. Keep the current deadline and sales off in the meantime.

### Optional private practice rehearsal

Internal purchase QA only. Omit both flags by default. After separate approval of the [EU practice deployment](../Service/practice.md), use both `--sponsored-practice --practice-host <reviewed-EU-hostname>` for archive and validation. The app binds App Attest keys to that host. Only practice challenges and signed practice submissions use it. Sign-in, billing and ordinary assistance keep their original host. Never put a customer token on the practice requests.

For the sponsored trial-first exercise, the note above the send button identifies OpenAI and asks for fictional details. Before starting the signed request, the app checks for visible text, the service limit of 400 Unicode scalars, and recognized private values such as codes, email addresses, phone numbers and web links. A flagged draft stays editable without spending the attempt. These heuristics can miss private details or flag ordinary numbers. Test with fictional data only. The offline exercise sends nothing.

Review the two deployments independently, including separate databases, the same approved app identity and build, production App Attest, provider region and budget. A distinct hostname does not prove residency. Confirm the signed build on a device before claiming pre-sign-in help works. This option does not implement a one-result paywall or change the service practice quota.

## Purchase QA privacy notice addition · draft for review

Use only with the approved purchase deployment’s actual hosting and retention disclosure. The published build 295 notice covers the free beta.

> **Testing Pro purchases.** When you check plans or restore a purchase, RevenueCat receives a random identifier linked to your NextBubble account, device information, the vendor identifier when available, language preferences and storefront. Apple handles payment. RevenueCat checks purchases and measures subscription activity. It receives no chat text, drafts or screenshots from NextBubble. Our service uses subscription status to grant access and enforce usage limits.
>
> Purchase updates may continue after sign-out while the app runs. Deleting your account flags the purchase identifier for separate cleanup. Apple and RevenueCat may retain purchase records. Deleting the app or your account does not cancel a subscription. Use Manage subscription in Account to review or cancel with Apple.
