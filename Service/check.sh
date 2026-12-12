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
npm test
if [[ -n "${1:-}" ]]; then
  # A load test can spend more than the entire iOS fixture's daily budget.
  # Use a fresh database so the contract always starts with its actual cap.
  createdb -h "$work" ios_contract
  node bridge.mjs &
  bridge=$!
  for _ in {1..100}; do
    if [[ -s "$work/port" ]]; then break; fi
    sleep 0.1
  done
  test -s "$work/port"
  ../scripts/check-keyboard.sh "$1" hosted "$(cat "$work/port")"
fi
