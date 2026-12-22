#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=${1:?Supply a disposable iPhone simulator UDID}
part=${2:-all}
[[ "$part" =~ ^(all|first-run|account|keyboard)$ ]] || { echo "Expected all, first-run, account or keyboard" >&2; exit 2; }
run_cases() {
  local log
  log=$(mktemp)
  "$@" | tee "$log"
  for name in $cases; do
    grep -Eq " $name.+'? passed" "$log" || { echo "Missing passing case $name" >&2; return 1; }
  done
  rm -f "$log"
}
first="FirstRunTests/testOnePathFromFirstReplyToHome"
account="SetupTests/testAddedWithoutAccessCanDeferButDoesNotPass AccountTests/testPersistedConsentAndSignOut"
case "$part" in
  all) selected="$first $account" ;;
  first-run) selected=$first ;;
  account) selected=$account ;;
  keyboard) selected= ;;
esac
if [[ -n "$selected" ]]; then
cases=
for name in $selected; do cases+=" ${name#*/}"; done
run_cases env ONLY_TESTS="$selected" bash scripts/check-companion.sh "$device"
fi
if [[ "$part" = all || "$part" = keyboard ]]; then
cases="testTranslationRetry testReviewedReplyWithDraft"
run_cases bash scripts/check-keyboard-ui.sh "$device" $cases
fi
