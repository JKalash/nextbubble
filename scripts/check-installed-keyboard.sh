#!/bin/bash
# Exercise the packaged keyboard in a different process. Never modify a
# pre-existing simulator or pair with a phone. SHARE_HANDOFF=1 instead
# tests a synthetic screenshot with Full Access on the temporary simulator.
# GUIDED_SETUP=1 checks V2 onboarding receipts, then the real share handoff.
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
xcodegen generate --spec hosted.yml
xcodebuild -project NextBubbleHosted.xcodeproj -scheme NextBubble -jobs 2 -destination "id=$device" \
    -derivedDataPath "$out/build" build > build.log 2>&1 || { tail -30 build.log; exit 1; }
cd InstalledKeyboard
xcodegen generate --spec probe.yml
xcodebuild -project Probe.xcodeproj -scheme Probe -jobs 2 -destination "id=$device" \
    -derivedDataPath "$out/build" build-for-testing > probe.log 2>&1 || { tail -30 probe.log; exit 1; }
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device"
xcrun simctl ui "$device" appearance dark
xcrun simctl install "$device" "$out/build/Build/Products/Debug-iphonesimulator/NextBubble.app"
result=0
unset TEST_RUNNER_NB_CHECK_SETUP TEST_RUNNER_NB_SHARE_SIMULATOR
if [[ "${GUIDED_SETUP:-0}" == 1 ]]; then
  export TEST_RUNNER_NB_SHARE_SIMULATOR="$device" TEST_RUNNER_NB_CHECK_SETUP=1
elif [[ "${SHARE_HANDOFF:-0}" == 1 ]]; then
  export TEST_RUNNER_NB_SHARE_SIMULATOR="$device"
fi
xcodebuild -project Probe.xcodeproj -scheme Probe -jobs 2 -destination "id=$device" \
    -derivedDataPath "$out/build" -parallel-testing-enabled NO -resultBundlePath "$out/Probe.xcresult" \
    test-without-building > test.log 2>&1 || result=$?
grep -E 'error:|failed|Test Case|TEST SUCCEEDED|Installed keyboard needed|Verified installed keyboard' test.log | cut -c1-220 | tail -20 || true
if [[ "${GUIDED_SETUP:-0}" == 1 ]]; then
  if ! grep -q 'Verified installed keyboard practice, paste and resume' test.log ||
     ! grep -q 'Verified shared screenshot in installed keyboard' test.log; then
    echo 'Missing guided setup verification' >&2
    result=1
  fi
elif [[ "${SHARE_HANDOFF:-0}" == 1 ]] && ! grep -q 'Verified shared screenshot in installed keyboard' test.log; then
  echo 'Missing share handoff verification' >&2
  result=1
fi
if [[ -n "${SCREENSHOT_DIR:-}" && -d "$out/Probe.xcresult" ]]; then
  xcrun xcresulttool export attachments --path "$out/Probe.xcresult" --output-path "$SCREENSHOT_DIR" >/dev/null
fi
exit "$result"
