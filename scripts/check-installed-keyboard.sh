#!/bin/bash
# Exercise the packaged keyboard in a different process. Never modify a
# pre-existing simulator, pair with a phone or enable Full Access.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
device=""
cleanup() {
  if [[ -n "$device" ]]; then
    xcrun simctl shutdown "$device" || true
    xcrun simctl delete "$device"
  fi
  rm -rf "$out"
}
trap cleanup EXIT
cp -R App CaptureShare Config Hosted Keyboard Shared project.yml hosted.yml "$out/"
cp -R Tests/InstalledKeyboard "$out/"
cp Tests/KeyboardUI/Portrait.swift "$out/InstalledKeyboard/Checks/"
cd "$out"
device=$(xcrun simctl create NextBubbleGrid com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro-Max com.apple.CoreSimulator.SimRuntime.iOS-27-2)
xcrun simctl boot "$device"
xcrun simctl ui "$device" appearance dark
xcodegen generate --spec hosted.yml
xcodebuild -project NextBubbleHosted.xcodeproj -scheme NextBubble -destination "id=$device" \
    -derivedDataPath "$out/build" build > build.log 2>&1 || { tail -30 build.log; exit 1; }
xcrun simctl install "$device" "$out/build/Build/Products/Debug-iphonesimulator/NextBubble.app"
cd InstalledKeyboard
xcodegen generate --spec probe.yml
result=0
xcodebuild -project Probe.xcodeproj -scheme Probe -destination "id=$device" \
    -derivedDataPath "$out/build" -parallel-testing-enabled NO -resultBundlePath "$out/Probe.xcresult" \
    test > test.log 2>&1 || result=$?
grep -E 'error:|failed|Test Case|TEST SUCCEEDED' test.log | cut -c1-220 | tail -20 || true
if [[ -n "${SCREENSHOT_DIR:-}" && -d "$out/Probe.xcresult" ]]; then
  xcrun xcresulttool export attachments --path "$out/Probe.xcresult" --output-path "$SCREENSHOT_DIR" >/dev/null
fi
exit "$result"
