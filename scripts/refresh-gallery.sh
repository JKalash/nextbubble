#!/bin/bash
# Use a dedicated simulator for the fictional chats, never a personal device.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
device=""
cleanup() {
  if [[ -n "$device" ]]; then xcrun simctl delete "$device" || true; fi
  rm -rf "$out"
}
trap cleanup EXIT
read -r model runtime < <(xcrun simctl list devices available --json | python3 -c '
import json,sys
phones = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(map(int, runtime.split(".iOS-")[1].split("-")))
    for d in devices:
        if version[0] >= 17 and d["name"].startswith("iPhone "):
            phones.append((version, "Pro Max" in d["name"], d["deviceTypeIdentifier"], runtime))
if not phones:
    sys.exit("Install an iPhone simulator with iOS 17 or later")
print(*max(phones)[-2:])
')
device=$(xcrun simctl create NextBubbleGallery "$model" "$runtime")
xcrun simctl bootstatus "$device" -b
xcrun simctl status_bar "$device" override --time 09:41 --batteryState charged --batteryLevel 100
capture() {
  local suite=$1 script=$2
  shift 2
  SCREENSHOT_DIR="$out/$suite" bash "$script" "$device" "$@" || {
    [[ -s "$out/$suite/passed.txt" ]] || return 1
    echo "::warning::Some $suite tests failed. Using only screenshots from passing tests."
  }
}
capture companion scripts/check-companion.sh
xcrun simctl ui "$device" appearance dark
# Skip keyboard checks without screenshots on the slower hosted runners.
cases=$(awk '/func test/ {name=$2; sub(/\(.*/, "", name)} /shot\("[A-Za-z0-9]+"\)/ {print name}' Tests/KeyboardUI/KeyboardUI.swift | sort -u)
capture keyboard scripts/check-keyboard-ui.sh $cases
xcrun simctl shutdown "$device"
# The cross-process checks assert exact key positions on this specific OS and phone.
if xcrun simctl list runtimes available | grep 'SimRuntime.iOS-27-2$' >/dev/null &&
   xcrun simctl list devicetypes | grep 'SimDeviceType.iPhone-18-Pro-Max)' >/dev/null; then
  SCREENSHOT_DIR="$out/installed" bash scripts/check-installed-keyboard.sh
  SHARE_HANDOFF=1 SCREENSHOT_DIR="$out/share" bash scripts/check-installed-keyboard.sh
else
  echo "Installed keyboard checks need iPhone 18 Pro Max on iOS 27.2. Keeping reviewed captures."
fi
python3 scripts/gallery.py "$out"
