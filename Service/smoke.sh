#!/bin/bash
# Real production entry point. Everything is temporary and restricted to loopback.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
unset PGHOST PGHOSTADDR PGDATABASE PGSERVICE PGPORT PGUSER PGOPTIONS PGSSLMODE PGPASSWORD
unset APPLE_PRODUCT_ID NODE_EXTRA_CA_CERTS APPLE_STORE_ENVIRONMENT APPLE_STORE_APP_ID
unset APPLE_STORE_KEY_FILE APPLE_STORE_KEY_ID APPLE_STORE_ISSUER_ID
work=$(mktemp -d /tmp/nb-tls.XXXXXXXX)
cleanup() {
  if [[ -n "${pid:-}" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" || true; fi
  pg_ctl -D "$work/db" -m fast stop >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
port() {
  node -e "const s=require('node:net').createServer(); s.listen(0,'127.0.0.1',()=>{console.log(s.address().port);s.close()})"
}
openssl rand -hex 32 > "$work/password"
initdb --no-locale -E UTF8 -D "$work/db" -U nbtest --pwfile="$work/password" \
  --auth-local=trust --auth-host=scram-sha-256 >/dev/null
openssl req -new -x509 -nodes -days 1 -newkey rsa:2048 -subj '/CN=localhost' \
  -addext 'basicConstraints=critical,CA:TRUE' -addext 'subjectAltName=IP:127.0.0.1,DNS:localhost' \
  -out "$work/db/server.crt" -keyout "$work/db/server.key" 2>"$work/openssl.log"
dbport=$(port)
pg_ctl -D "$work/db" -o "-h 127.0.0.1 -p $dbport -k $work -c ssl=on" -l "$work/log" start >/dev/null
psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 -f schema.sql >/dev/null
psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 -f ../Deployment/runtime.sql >/dev/null
openssl rand -hex 32 > "$work/runtime"
printf "ALTER ROLE nb_runtime PASSWORD '%s';\n" "$(cat "$work/runtime")" | \
  psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 >/dev/null
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 -out "$work/test.p8"
unset APPLE_SIGN_IN_KEY_FILE
export NB_STAGE=eu-staging NB_EU_PROJECT_CONFIRMED=true NODE_ENV=production NB_LOGIN_INGRESS=private-alb
export APPLE_SIGN_IN_KEY_BASE64="$(openssl base64 -A -in "$work/test.p8")" APPLE_SIGN_IN_KEY_ID=test APPLE_TEAM_ID=test
export APPLE_BUNDLE_ID=org.example.offline OPENAI_API_KEY=synthetic MAX_DAILY_REQUESTS=1
export PG_CA_BASE64="$(openssl base64 -A -in "$work/db/server.crt")"
export DATABASE_URL="postgresql://nb_runtime:$(cat "$work/runtime")@127.0.0.1:$dbport/postgres"
export MASTER_KEY="$(openssl rand -base64 32)" PORT="$(port)" BIND_ADDRESS=127.0.0.1
node server.mjs >"$work/out" 2>"$work/err" &
pid=$!
node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {setTimeout as delay} from 'node:timers/promises'
const origin = 'http://127.0.0.1:'+process.env.PORT
let ready = false
for (let i=0;i<60;i++) {
  if (await fetch(origin+'/ready').then(r=>r.ok).catch(()=>false)) { ready=true; break }
  await delay(100)
}
assert.ok(ready, 'server failed to start or connect over TLS')
assert.equal((await fetch(origin+'/v1/challenge',{method:'POST'})).status,400)
const challenge = await (await fetch(origin+'/v1/challenge',{
  method:'POST',headers:{'x-forwarded-for':'192.0.2.1, 198.51.100.2'}
})).json()
assert.equal(challenge.nonce.length,43)
assert.equal((await fetch(origin+'/v1/assist',{method:'POST'})).status,401)
console.log('Production server started over verified Postgres TLS, issued a challenge and refused unauthenticated inference')
JS

# Test a second deployment on a different port, sharing the pinned database.
export PORT="$(port)"
node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {randomBytes} from 'node:crypto'
const env = {...process.env,MASTER_KEY:randomBytes(32).toString('base64')}
const attempt = spawnSync(process.execPath,['server.mjs'],{env,timeout:7000,encoding:'utf8'})
assert.equal(attempt.status,1)
assert.ok(attempt.stderr.includes('Check database binding'))
for (const name of ['MASTER_KEY','DATABASE_URL','APPLE_SIGN_IN_KEY_BASE64']) {
  assert.ok(!(attempt.stderr + attempt.stdout).includes(env[name]))
}
console.log('Production startup refused the wrong master key before listening')
JS

# SELECT alone lets startup inspect columns but cannot queue, lease or
# acknowledge a revocation. Test each permission in this disposable database.
for permission in INSERT UPDATE DELETE; do
  psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 \
    -c "REVOKE $permission ON pending_revocations FROM nb_runtime" >/dev/null
  node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
const attempt = spawnSync(process.execPath,['server.mjs'],{timeout:4000,encoding:'utf8'})
assert.equal(attempt.status,1,'incomplete revocation grants must refuse startup')
assert.ok(attempt.stderr.includes('Check database binding'))
JS
  psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 \
    -c "GRANT $permission ON pending_revocations TO nb_runtime" >/dev/null
done
echo 'Production startup refused incomplete revocation grants'

# A task may stop long before the first minute report. Check the last
# interval after shutdown without printing anything from the raw log.
kill -TERM "$pid"
wait "$pid"
pid=
node --input-type=module - "$work/out" <<'JS'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const reports = readFileSync(process.argv[2],'utf8').trim().split('\n').filter(Boolean)
assert.ok(reports.length,'missing final aggregate during shutdown')
let successes = 0, rejected = 0
for (const line of reports) {
  let summary
  try { summary = JSON.parse(line) } catch { assert.fail('unexpected output during the TLS check') }
  assert.ok(Object.entries(summary).every(([key,n])=>
    ['active','peak_active','http_200','http_400','http_401','under_1s','under_2_5s','under_5s','over_5s'].includes(key) &&
    Number.isSafeInteger(n) && n>=0))
  successes += summary.http_200 ?? 0
  rejected += summary.http_401 ?? 0
}
assert.equal(successes,2)
assert.equal(rejected,1)
assert.equal(JSON.parse(reports.at(-1)).active,0)
console.log('Graceful stop preserved the final numeric summary without request details')
JS

# Fail one background sweep after startup using a statement trigger in the
# disposable test database. Only a fixed numeric counter may leave the process.
psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
CREATE FUNCTION fail_sweep() RETURNS trigger LANGUAGE plpgsql AS $$
  BEGIN RAISE EXCEPTION 'synthetic private detail'; END
$$;
CREATE TRIGGER fail_sweep BEFORE DELETE ON pending_revocations
  FOR EACH STATEMENT EXECUTE FUNCTION fail_sweep();
SQL
node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
const script = "await import('./server.mjs'); setTimeout(()=>process.emit('SIGTERM'),150)"
const attempt = spawnSync(process.execPath,['--no-deprecation','--input-type=module','-e',script],{timeout:7000,encoding:'utf8'})
assert.equal(attempt.status,0)
assert.ok(!attempt.stderr && !attempt.stdout.includes('synthetic private detail'))
const lines = attempt.stdout.trim().split('\n')
assert.ok(lines.includes('{"apple_revocation_queue_error":1}'))
console.log('A failed revocation sweep reported a numeric error without database details')
JS
