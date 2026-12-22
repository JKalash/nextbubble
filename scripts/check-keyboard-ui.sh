#!/bin/bash
# Render the extension's real SwiftUI surface inside a synthetic conversation.
# Uses a dedicated simulator test app, private pasteboard and local URLProtocol.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Specify a dedicated iPhone simulator UDID}
source scripts/lock-simulator.sh "$device"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/Host"
cp Shared/*.swift CaptureShare/*.swift Hosted/Shared/Access.swift Keyboard/*.swift Tests/KeyboardLab/*.swift "$out/Host/"
cp Tests/InstalledKeyboard/Field/SampleChat.swift "$out/Host/"
cp -R Tests/KeyboardUI "$out/"
cp Config/Shared.entitlements "$out/"
cd "$out"
cat > project.yml <<'EOF'
name: KeyboardLab
options:
  deploymentTarget:
    iOS: "17.0"
settings:
  base:
    SWIFT_VERSION: "5.0"
    TRANSLATE_BUNDLE_BASE: org.nextbubble.keyboard-lab
    SWIFT_ACTIVE_COMPILATION_CONDITIONS: NEXTBUBBLE_HOSTED
targets:
  KeyboardLab:
    type: application
    platform: iOS
    sources: [Host]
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
        NBSERVICE_HOST: synthetic.invalid
        NBPRIVACY_URL: https://synthetic.invalid/privacy
  KeyboardUITests:
    type: bundle.ui-testing
    platform: iOS
    sources: [KeyboardUI]
    dependencies:
      - target: KeyboardLab
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $(TRANSLATE_BUNDLE_BASE).ui
        GENERATE_INFOPLIST_FILE: YES
        TEST_TARGET_NAME: KeyboardLab
schemes:
  KeyboardLab:
    build:
      targets:
        KeyboardLab: all
    test:
      targets: [KeyboardUITests]
EOF
xcodegen generate
result=0
# Optionally restrict a local run to one UI test or a group of related cases.
shift
targets=()
for test_case in "$@"; do
  [[ "$test_case" =~ ^test[A-Za-z0-9_]+$ ]] || exit 2
  targets+=("-only-testing:KeyboardUITests/KeyboardUI/$test_case")
done
# Build before booting. A simulator's first start otherwise slows the compiler.
if ! xcodebuild -project KeyboardLab.xcodeproj -scheme KeyboardLab -destination "id=$device" \
    -derivedDataPath "$out/build" ${targets[@]+"${targets[@]}"} build-for-testing > "$out/build.log" 2>&1; then
  grep -E 'error:' "$out/build.log" | cut -c1-400 || tail -40 "$out/build.log"
  exit 1
fi
xcrun simctl bootstatus "$device" -b >&2
xcodebuild -project KeyboardLab.xcodeproj -scheme KeyboardLab -destination "id=$device" \
    -derivedDataPath "$out/build" -parallel-testing-enabled NO -resultBundlePath "$out/UI.xcresult" \
    ${targets[@]+"${targets[@]}"} test-without-building > "$out/ui.log" 2>&1 || result=$?
grep -E 'error:|failed|Test Case|TEST SUCCEEDED' "$out/ui.log" | cut -c1-245 | tail -28 || true
# Always list every failure, even when the tail above scrolls past it.
if [[ "${result:-0}" != 0 ]]; then
  echo '--- Failures'
  grep -E "error: |' failed \(" "$out/ui.log" | cut -c1-400 || true
fi
if [[ -n "${SCREENSHOT_DIR:-}" && -d "$out/UI.xcresult" ]]; then
  xcrun xcresulttool export attachments --path "$out/UI.xcresult" --output-path "$SCREENSHOT_DIR" >/dev/null
  if [[ "$result" != 0 ]]; then
    # A gallery run can still use named screenshots from completed, passing cases.
    sed -nE 's/^Test Case .-\[[^.]+\.([A-Za-z0-9_]+) ([A-Za-z0-9_]+)\]. passed .*/\1\/\2()/p' "$out/ui.log" > "$SCREENSHOT_DIR/passed.txt"
  fi
fi
exit "$result"
