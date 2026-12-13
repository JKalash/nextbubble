# NextBubble purchase QA

Local development only. Sales remain disabled. The [offer proposal](subscriptions.md) is a hypothesis. The companion controls are temporary for testing. Claude Design owns the visual exploration.

## Reproduce without a charge

Use a disposable source copy on a Mac with Xcode, XcodeGen, Node 24, PostgreSQL 17 and OpenSSL 3. SwiftPM needs the [pinned SDK](https://github.com/RevenueCat/purchases-ios/releases/tag/5.102.3). No working key, signing identity, vendor account or device is needed for these checks.

```sh
npm ci --prefix Service --ignore-scripts
bash Service/check.sh
bash Service/smoke.sh
python3 scripts/test-release.py
out="$(mktemp -d)"
xcodegen generate --spec revenuecat-sandbox.yml
xcodebuild -quiet -project NextBubblePurchaseQA.xcodeproj -scheme NextBubble \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$out" CODE_SIGNING_ALLOWED=NO \
  NEXTBUBBLE_RC_PUBLIC_KEY=appl_synthetic NEXTBUBBLE_RC_MONTHLY_SKU=test.month \
  NEXTBUBBLE_RC_ANNUAL_SKU=test.year build
python3 scripts/check-purchase-qa.py "$out/Build/Products/Release-iphonesimulator/NextBubble.app"
```

The simulator fixture checks linkage and configuration only. A verified Apple sandbox app transaction matching the bundle is required before SDK startup. A local StoreKit configuration or a production receipt cannot start checkout. The pilot archive check rejects this app. Keep the existing free TestFlight build and its [temporary tester grants](subscriptions.md#granting-free-private-pilot-access) separate.

## Isolated configuration after approval

1. Use a separate bundle, app group, Apple login configuration, protected host, credentials and empty database. Keep inference data fictional. The sandbox uses the global service mode. It is outside the private EU pilot. Keep the private service and its container allowlist unchanged.
2. Apply Service/schema.sql, Service/revenuecat.sql and Deployment/runtime.sql as owner. Run `GRANT SELECT, INSERT, UPDATE, DELETE ON rc_access, rc_events TO nb_runtime` in the QA database only. Use the restricted runtime role. The initial binding pins the service identity, project, app, entitlement and product mapping.
3. Run the normal source entry point `node Service/server.mjs` with its Apple sign-in, TLS, master key, request cap and service settings. Set `NB_STAGE=global` and `NB_BILLING=revenuecat-sandbox`. Omit Apple Store billing variables, private pilot ingress flags and sponsored practice. Use the following server variables with the `REVENUECAT_` prefix.

| Suffix | Value |
| --- | --- |
| PROJECT_ID, APP_ID, ENTITLEMENT_ID | Internal identifiers for the isolated project, app and entitlement |
| MONTHLY_PRODUCT_ID, ANNUAL_PRODUCT_ID | Internal RevenueCat product IDs |
| MONTHLY_SKU, ANNUAL_SKU | Corresponding Apple product identifiers |
| SECRET_KEY | Private v2 key with [customer subscription](https://www.revenuecat.com/docs/api-v2/customer/resources) and [product](https://www.revenuecat.com/docs/api-v2/product) read permissions |
| WEBHOOK_SECRET | Independent random value, e.g. 32 bytes encoded as hex |

4. Configure the [webhook](https://www.revenuecat.com/docs/integrations/webhooks) only after dedicated ingress is approved. Forward only sandbox events for this app to POST /v1/revenuecat-events with an Authorization header containing Bearer followed by a space and the webhook secret. Keep headers and payloads out of logs. Never expose the private inference API.
5. The QA app needs a matching service host, public privacy URL, allowance and app identity. Use the three build settings in the fixture above with the app’s public iOS SDK key and actual SKUs. Configure one current offering with monthly and annual packages in the same subscription group, no Family Sharing or installments. Only the annual plan supports an optional introductory free trial. Unknown eligibility hides that offer. Check localized terms again at checkout.

## Access and remaining evidence

The app associates a [random customer ID](https://www.revenuecat.com/docs/customers/identifying-customers) with the signed-in profile. The server verifies ownership and period independently. An authenticated POST /v1/billing/refresh takes an empty JSON object. Webhooks trigger a new lookup. Completed event digests expire after seven days. Ordinary free usage requires no provider lookup. Previously verified subscriptions refresh on activity after two minutes or at expiry, with a 15-second cooldown. Verification expires after five minutes at most and never extends past the verified period. A failed check can temporarily show free limits. Restore is user initiated.

Before any rollout, confirm the vendor schema, effective rate limits and latency against a real test project. The general 10,000-account load test uses synthetic providers and does not size RevenueCat. Verify purchase, cancellation, pending approval, renewal, grace, billing retry, refund, restore after reinstall, second device, account switch, transfer policy and deletion with a sandbox tester. Check the [subscription lifecycle](https://www.revenuecat.com/docs/api-v2/subscription-data-model) against the actual responses. Validate Apple sign-in, entitlements and privacy disclosures on a signed build.

Account deletion removes the local server mapping. RevenueCat test records can persist. Confirm provider deletion and retention, sign-out behavior of the configured SDK and restoration after account recreation before using customer data. Direct StoreKit subscribers need a recovery plan before any migration. No production billing mode or approved paid offer exists in this adapter.
