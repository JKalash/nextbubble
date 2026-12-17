#!/bin/bash
# Compile the actual adapter with in-memory StoreKit, RevenueCat and account
# fixtures. Never install an app or configure either vendor SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
# Provide a real bundle identifier for the receipt check.
mkdir -p "$out/Test.app/Contents/MacOS"
cat > "$out/Test.app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>org.example.purchase-check</string>
  <key>CFBundleExecutable</key><string>Check</string>
</dict></plist>
PLIST
sed '/^import RevenueCat$/d; /^import StoreKit$/d' Hosted/App/RevenueCatSandbox.swift > "$out/Adapter.swift"
# Exercise the exact Foundation terms formatter with verified storefront fixtures.
sed -n '/^private struct PlansCopy {$/,/^}$/p' Hosted/App/SandboxPlans.swift \
  | sed 's/^private struct PlansCopy/struct PlansCopy/' >> "$out/Adapter.swift"
xcrun swiftc -j 1 -parse-as-library -module-cache-path "$out/cache" \
  -D NEXTBUBBLE_HOSTED -D NEXTBUBBLE_REVENUECAT \
  "$out/Adapter.swift" Tests/SandboxOfferChecks.swift -o "$out/Test.app/Contents/MacOS/Check"
"$out/Test.app/Contents/MacOS/Check"
