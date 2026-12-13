#!/bin/bash
# Compare two successful, unsigned simulator builds. Never sign or upload.
set -euo pipefail
[[ $# == 2 ]] || { echo "Specify the free hosted app and purchase QA app" >&2; exit 2; }
pilot=$1
qa=$2
here=$(cd "$(dirname "$0")" && pwd)
python3 "$here/check-release.py" --fixture "$pilot"
python3 "$here/check-purchase-qa.py" --fixture "$qa"
# Require a specific mismatch. An unreadable bundle or a broken inspector
# must never look like successful isolation.
if reason=$(python3 "$here/check-release.py" --fixture "$qa" 2>&1) ||
    ! grep -Fxq 'Unexpected RevenueCat configuration in the free pilot' <<< "$reason"; then
    echo "Free pilot checks did not reject purchase QA configuration" >&2
    exit 1
fi
if reason=$(python3 "$here/check-purchase-qa.py" --fixture "$pilot" 2>&1) ||
    ! grep -Fxq 'Unexpected bundle identifier' <<< "$reason"; then
    echo "Purchase checks did not reject the pilot identity" >&2
    exit 1
fi
echo "Pilot and purchase fixtures each excluded the other build."
