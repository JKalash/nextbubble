#!/bin/bash
# Builds an isolated hosted app without any network destination or custom entitlements.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Specify a dedicated iPhone simulator UDID}
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cp -R App CaptureShare Hosted Keyboard Shared Tests/CompanionUI project.yml hosted.yml "$out/"
mkdir -p "$out/Config"
cp Config/*.plist Config/Shared.entitlements "$out/Config/"
cd "$out"
cat > ui.yml <<'EOF'
include:
  - hosted.yml
name: CompanionTest
settings:
  base:
    TRANSLATE_BUNDLE_BASE: org.nextbubble.offline-companion-tests
targets:
  NextBubble:
    settings:
      base:
        CODE_SIGN_ENTITLEMENTS: Config/Shared.entitlements
  CompanionUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [CompanionUI]
    dependencies:
      - target: NextBubble
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: org.nextbubble.offline-companion-tests.ui
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: NextBubble
schemes:
  NextBubble:
    test:
      targets: [CompanionUITests]
EOF
xcodegen generate --spec ui.yml
result=0
xcodebuild -project CompanionTest.xcodeproj -scheme NextBubble -destination "id=$device" \
    -derivedDataPath "$out/build" -parallel-testing-enabled NO -resultBundlePath "$out/UI.xcresult" \
    test > "$out/ui.log" 2>&1 || result=$?
grep -E 'error:|failed|Test Case|TEST SUCCEEDED' "$out/ui.log" | cut -c1-220 | tail -25 || true
if [[ -n "${SCREENSHOT_DIR:-}" ]]; then
  xcrun xcresulttool export attachments --path "$out/UI.xcresult" --output-path "$SCREENSHOT_DIR" >/dev/null
fi
exit "$result"
