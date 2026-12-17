#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
unset PGHOST PGHOSTADDR PGDATABASE PGSERVICE PGPORT PGUSER PGOPTIONS PGSSLMODE PGPASSWORD
work=$(mktemp -d /tmp/nextbubble-check.XXXXXXXX)
cleanup() {
  if [[ -n "${bridge:-}" ]]; then kill "$bridge" 2>/dev/null || true; wait "$bridge" || true; fi
  pg_ctl -D "$work/db" -m fast stop >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
initdb --no-locale -E UTF8 -D "$work/db" -A trust >/dev/null
pg_ctl -D "$work/db" -o "-h '' -k $work" -l "$work/log" start >/dev/null
export NB_TEST_SOCKET="$work"
if [[ -n "${2:-}" && "$2" != --billing-only ]] || (( $# > 2 )); then
  echo "Usage: bash Service/check.sh [simulator-udid [--billing-only]]" >&2
  exit 2
fi
# The load test can spend the entire daily budget. Both iOS fixtures get
# fresh databases, separate product settings and their own loopback ports.
start_contract() {
  local name=$1
  createdb -h "$work" "$name"
  node bridge.mjs "$name" &
  bridge=$!
  for _ in {1..100}; do
    if [[ -s "$work/$name.port" ]]; then return; fi
    kill -0 "$bridge"
    sleep 0.1
  done
  echo "Timed out waiting for $name" >&2
  return 1
}
if [[ "${2:-}" != --billing-only ]]; then
  if [[ -n "${SERVICE_LCOV:-}" ]]; then
    node --experimental-test-coverage --test-coverage-include='*.mjs' \
      --test-coverage-exclude='*.test.mjs' --test-reporter=spec --test-reporter-destination=stdout \
      --test-reporter=lcov --test-reporter-destination="$SERVICE_LCOV" --test *.test.mjs
    grep -q '^SF:' "$SERVICE_LCOV"
  else
    npm test
  fi
  if [[ -n "${1:-}" ]]; then
    start_contract ios_contract
    ../scripts/check-keyboard.sh "$1" hosted "$(cat "$work/ios_contract.port")"
    kill "$bridge"
    wait "$bridge"
    bridge=
  fi
fi
if [[ -n "${1:-}" ]]; then
  start_contract ios_billing
  ../scripts/check-billing.sh "$1" --service
fi
