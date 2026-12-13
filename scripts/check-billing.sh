#!/bin/bash
# Simulator only. Copy the project so sales flags, fake responses, and the
# synthetic StoreKit catalogue can never affect the pilot build or archive.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Specify the UDID of a disposable iPhone simulator}
[[ "$device" =~ ^[0-9A-Fa-f-]{36}$ ]] || exit 1
source scripts/lock-simulator.sh "$device"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp -R App Shared Hosted Tests/Billing "$out/"
cp Config/Shared.entitlements "$out/"
if [[ "${2:-}" == --service ]]; then
  [[ "$NB_TEST_SOCKET" =~ ^/tmp/nextbubble-check\.[a-zA-Z0-9]+$ ]]
  port=$(cat "$NB_TEST_SOCKET/ios_billing.port")
  [[ "$port" =~ ^[0-9]{1,5}$ ]]
  mv "$out/Billing/SubscriptionTests.swift" "$out/"
  cp Tests/BillingContractTests.swift "$out/Billing/"
  export BILLING_TEST_PORT="$port"
else
  unset BILLING_TEST_PORT
fi
cd "$out"
mv Billing/BillingTransport.swift Hosted/App/
mv Billing/Products.storekit App/
python3 - <<'PY'
from pathlib import Path
import os
# Do not install the application's startup listeners. Tests drive the real
# transaction consumer after a local StoreKit session is running.
app = Path("App/NextBubbleApp.swift")
body = app.read_text()
app.write_text(body[:body.index("@main")] + """
@main struct TestApp: App {
    var body: some Scene { WindowGroup { Text("Offline billing tests") } }
}
""" + body[body.index("struct ConversationPrivacyCover"):])
# Only a disposable project can be redirected to the local test service.
if port := os.environ.get("BILLING_TEST_PORT"):
    service = Path("Hosted/Shared/Access.swift")
    url = r'https://\(host)/v1/'
    source = service.read_text()
    assert source.count(url) == 1
    service.write_text(source.replace(url,f"http://127.0.0.1:{port}/v1/"))
    raise SystemExit
# Every URLSession request is handled in process or fails the test.
client = Path("Shared/AIClient.swift")
body = client.read_text()
assert body.count("config.urlCache = nil") == 1
client.write_text(body.replace("config.urlCache = nil","config.protocolClasses = [BillingTransport.self]"))
PY
cat > project.yml <<'YML'
name: BillingHost
options:
  deploymentTarget:
    iOS: "17.0"
settings:
  base:
    SWIFT_VERSION: "5.0"
    TRANSLATE_BUNDLE_BASE: org.nextbubble.offline-billing-tests
    SWIFT_ACTIVE_COMPILATION_CONDITIONS: NEXTBUBBLE_HOSTED NEXTBUBBLE_SALES
targets:
  BillingHost:
    type: application
    platform: iOS
    sources:
      - path: App
        excludes: [Products.storekit]
      - path: App/Products.storekit
        buildPhase: resources
      - Shared
      - Hosted/App
      - path: Hosted/Shared
        excludes: [PrivacyInfo.xcprivacy]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $(TRANSLATE_BUNDLE_BASE)
        CODE_SIGN_ENTITLEMENTS: Shared.entitlements
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_UILaunchScreen_Generation: YES
    info:
      path: Host.plist
      properties:
        TranslateAccessGroup: $(AppIdentifierPrefix)$(TRANSLATE_BUNDLE_BASE).shared
        NBSERVICE_HOST: billing.invalid
        NBPRIVACY_URL: https://billing.invalid/privacy
  BillingTests:
    type: bundle.unit-test
    platform: iOS
    sources: [Billing]
    dependencies:
      - target: BillingHost
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $(TRANSLATE_BUNDLE_BASE).tests
        GENERATE_INFOPLIST_FILE: YES
schemes:
  BillingHost:
    build:
      targets:
        BillingHost: all
    test:
      targets: [BillingTests]
YML
xcodegen generate
result=0
xcodebuild -jobs 2 -project BillingHost.xcodeproj -scheme BillingHost -destination "platform=iOS Simulator,id=$device" \
    -derivedDataPath "$out/build" -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 60 test > "$out/build.log" 2>&1 || result=$?
grep -E 'error:|failed|Test Case|TEST SUCCEEDED|Executed [1-9]' "$out/build.log" | cut -c1-260 | tail -35 || true
exit "$result"
