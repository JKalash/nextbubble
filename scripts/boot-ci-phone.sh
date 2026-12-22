#!/bin/bash
set -euo pipefail
device=$(xcrun simctl list devices available --json | python3 -c '
import json,sys
devices = json.load(sys.stdin)["devices"]
available = []
for runtime, phones in devices.items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(part) for part in runtime.split(".iOS-")[-1].split("-"))
    for phone in phones:
        name = phone.get("name", "")
        if version[0] >= 17 and name.startswith("iPhone ") and phone.get("isAvailable"):
            available.append((version, "Pro Max" in name, name, phone["udid"]))
if not available:
    raise SystemExit("Install an iPhone Simulator runtime for iOS 17 or later")
print(max(available)[-1])
')
# PICK_ONLY lets a suite build before the simulator competes for the processor.
if [[ -z "${PICK_ONLY:-}" ]]; then xcrun simctl bootstatus "$device" -b >&2; fi
echo "$device"
