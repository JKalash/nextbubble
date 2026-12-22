#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Supply a disposable iPhone simulator UDID}
part=${2:-all}
[[ "$part" =~ ^(all|app|keyboard)$ ]] || { echo "Expected all, app or keyboard" >&2; exit 2; }
run_cases() {
  local log
  log=$(mktemp)
  "$@" | tee "$log"
  for name in $cases; do
    grep -Eq " $name.+'? passed" "$log" || { echo "Missing passing case $name" >&2; return 1; }
  done
  rm -f "$log"
}
if [[ "$part" != keyboard ]]; then
cases="testOnePathFromFirstReplyToHome testAddedWithoutAccessCanDeferButDoesNotPass testPersistedConsentAndSignOut"
run_cases env CRITICAL_UI=1 bash scripts/check-companion.sh "$device"
fi
if [[ "$part" != app ]]; then
cases="testTranslationRetry testReviewedReplyWithDraft"
run_cases bash scripts/check-keyboard-ui.sh "$device" $cases
fi
