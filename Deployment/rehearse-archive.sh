#!/bin/bash
# Real PostgreSQL archive replay with generated identities and no external connections.
set -euo pipefail
if (( $# )); then echo 'The local recovery drill takes no arguments.' >&2; exit 2; fi
unset CDPATH
cd "$(dirname "$0")/../Service"
umask 077
work=$(mktemp -d /tmp/nb-wal.XXXXXXXX)
only() { env -i PATH="$PATH" HOME="$work" LC_ALL=C "$@"; }
cleanup() {
  local result=$?
  trap - EXIT INT TERM
  for cluster in source incomplete recovered; do
    if [[ -f "$work/$cluster/postmaster.pid" ]] && ! only pg_ctl -D "$work/$cluster" -m fast -w stop >/dev/null; then
      echo "Database shutdown failed. Retained $work for inspection." >&2
      exit 1
    fi
  done
  rm -rf -- "$work"
  exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$work/archive" "$work/empty"
conn=(-h "$work" -p 5432 -U nb_rehearsal -w)
sql() { only psql -X -qAt -v ON_ERROR_STOP=1 "${conn[@]}" -d postgres "$@"; }
start() {
  only pg_ctl -D "$work/$1" -l "$work/$1.log" -w -t 25 \
    -o "-h '' -p 5432 -k $work -c unix_socket_permissions=0700" start >/dev/null
}
only initdb --no-locale -E UTF8 -D "$work/source" -U nb_rehearsal --auth-local=trust --auth-host=reject >/dev/null
cat >>"$work/source/postgresql.conf" <<EOF
archive_mode = on
archive_command = 'test ! -f $work/archive/%f && cp %p $work/archive/%f.tmp && mv $work/archive/%f.tmp $work/archive/%f'
EOF
start source
sql -f schema.sql -f ../Deployment/runtime.sql
if sql -f ../Deployment/quarantine.sql >"$work/refused" 2>&1; then
  echo 'Quarantine must refuse an unfenced runtime' >&2
  exit 1
fi
grep -q 'disable runtime login' "$work/refused"
only node recovery-fixture.mjs "$work" before
only pg_basebackup "${conn[@]}" -D "$work/base" -X stream -c fast
only pg_verifybackup "$work/base"
# Ensure the final writes are beyond the WAL included with the base backup.
sql -c "SELECT pg_switch_wal()" >/dev/null
only node recovery-fixture.mjs "$work" after
sql -c 'ALTER ROLE nb_runtime NOLOGIN'
[[ "$(sql -c "SELECT count(*) FROM pg_stat_activity WHERE usename='nb_runtime'")" = 0 ]]
marker="cutover_$(only node -p "require('node:crypto').randomUUID().replaceAll('-','')")"
segment=$(sql -c "SELECT pg_walfile_name(pg_create_restore_point('$marker'))")
sql -c 'SELECT pg_switch_wal()' >/dev/null
for _ in {1..150}; do
  if [[ -s "$work/archive/$segment" ]]; then break; fi
  sleep 0.1
done
test -s "$work/archive/$segment"
only pg_ctl -D "$work/source" -m fast -w stop >/dev/null
# From this point on the source is offline. Only the base and archive are available.
prepare() {
  cp -R "$work/base" "$work/$1"
  cat >>"$work/$1/postgresql.conf" <<EOF
archive_mode = off
restore_command = 'cp $work/$2/%f %p'
recovery_target_name = '$marker'
recovery_target_action = 'promote'
hot_standby = off
EOF
  touch "$work/$1/recovery.signal"
}
prepare incomplete empty
if start incomplete 2>"$work/negative"; then
  echo 'Incomplete archive unexpectedly promoted' >&2
  exit 1
fi
grep -q 'recovery ended before configured recovery target was reached' "$work/incomplete.log"
echo 'PASS  Missing archive refused promotion before cutover'
prepare recovered archive
start recovered
grep -q "recovery stopping at restore point.*$marker" "$work/recovered.log"
[[ "$(sql -c 'SELECT pg_is_in_recovery()')" = f ]]
[[ "$(sql -c "SELECT rolcanlogin FROM pg_roles WHERE rolname='nb_runtime'")" = f ]]
sql -f ../Deployment/quarantine.sql
[[ "$(sql -c 'SELECT count(*) FROM sessions')" = 0 ]]
[[ "$(sql -c 'SELECT count(*) FROM challenges')" = 0 ]]
[[ "$(sql -c 'SELECT count(*) FROM accounts WHERE paid_until IS NOT NULL OR checked_at IS NOT NULL')" = 0 ]]
# Private test socket only, after quarantine. Never run this script against a deployment.
sql -c 'ALTER ROLE nb_runtime LOGIN'
only node recovery-fixture.mjs "$work" verify
