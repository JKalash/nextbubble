#!/bin/bash
# Run with ./scripts/check-keyboard.sh <simulator-UDID>. Requires XcodeGen.
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Specify the UDID of an iPhone simulator}
source scripts/lock-simulator.sh "$device"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
mkdir "$out/Host"
cp Shared/*.swift Keyboard/*.swift "$out/Host/"
cp -R Tests/KeyboardHosted "$out/"
cp Tests/KeyboardUI/Portrait.swift "$out/KeyboardHosted/"
if [[ "${2:-}" = hosted ]]; then
  cp Hosted/Shared/Access.swift "$out/Host/"
  mv "$out/KeyboardHosted/KeyboardTests.swift" "$out/"
  cp Tests/HostedAccountTests.swift "$out/KeyboardHosted/"
  if [[ -n "${3:-}" ]]; then
    [[ "$3" =~ ^[0-9]{1,5}$ ]] || exit 1
    cp Tests/ServiceContractTests.swift "$out/KeyboardHosted/"
    # Redirect only this disposable test copy. Production builds permit HTTPS exclusively.
    python3 - "$out/Host/Access.swift" "$3" <<'PYBRIDGE'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
prefix = r'https://\(host)/v1/'
assert s.count(prefix) == 1
p.write_text(s.replace(prefix,'http://127.0.0.1:'+sys.argv[2]+'/v1/'))
PYBRIDGE
    sed -i '' "s|https://synthetic.invalid/v1/assist|http://127.0.0.1:$3/v1/assist|" "$out/KeyboardHosted/HostedAccountTests.swift"
  fi
fi
cp Config/Shared.entitlements "$out/"
cd "$out"
cat > Host/App.swift <<'SWIFT'
import SwiftUI
@main struct TestHost: App {
    var body: some Scene { WindowGroup { Text("Keyboard tests") } }
}
SWIFT
cat > project.yml <<'YML'
name: KeyboardHost
options:
  deploymentTarget:
    iOS: "17.0"
settings:
  base:
    SWIFT_VERSION: "5.0"
    TRANSLATE_BUNDLE_BASE: org.nextbubble.offline-keyboard-tests
targets:
  KeyboardHost:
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
  KeyboardHosted:
    type: bundle.unit-test
    platform: iOS
    sources: [KeyboardHosted]
    dependencies:
      - target: KeyboardHost
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: $(TRANSLATE_BUNDLE_BASE).tests
        GENERATE_INFOPLIST_FILE: YES
schemes:
  KeyboardHost:
    build:
      targets:
        KeyboardHost: all
    test:
      targets: [KeyboardHosted]
YML
if [[ "${2:-}" = hosted ]]; then
  sed -i '' -e 's/offline-keyboard-tests/hosted-keyboard-tests/' \
    -e '/    SWIFT_VERSION:/a\
    SWIFT_ACTIVE_COMPILATION_CONDITIONS: NEXTBUBBLE_HOSTED
' -e '/        TranslateAccessGroup:/a\
        NBSERVICE_HOST: synthetic.invalid\
        NBPRIVACY_URL: https://synthetic.invalid/privacy
' project.yml
fi
xcodegen generate
xcodebuild -project KeyboardHost.xcodeproj -scheme KeyboardHost \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$out/build" \
    -parallel-testing-enabled NO test > "$out/build.log" 2>&1 || {
    tail -100 "$out/build.log"
    echo '--- Failures'
    grep -A8 -E "error: |' failed \(" "$out/build.log" | cut -c1-600 || true
    exit 1
}
grep -E 'Test Case .* passed|Executed [1-9][0-9]* tests' "$out/build.log"
