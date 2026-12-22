#!/bin/bash
# Inspect and start the exact local image intended for the free pilot.
# Uses only generated keys, an internal Docker network and a disposable database.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
image=${1:?Specify a locally built NextBubble image}
image=$(docker image inspect --format '{{.Id}}' "$image")
[[ "$(docker image inspect --format '{{.Os}}/{{.Architecture}}:{{.Config.User}}' "$image")" == linux/amd64:node ]] || { echo "Expected a non-root linux/amd64 service image" >&2; exit 1; }
pg=postgres:17-bookworm@sha256:1eff563f6c868b9b433566e9f3cf6e5c79fbd3b95bf70ec7277d376cdbfc50d7
work=$(mktemp -d)
net=
database=
api=
cleanup() {
  for container in "$api" "$database"; do
    if [[ -n "$container" ]]; then docker rm -fv "$container" >/dev/null 2>&1 || true; fi
  done
  if [[ -n "$net" ]]; then docker network rm "$net" >/dev/null 2>&1 || true; fi
  rm -rf "$work"
}
trap cleanup EXIT
net=$(docker network create --internal "nb-test-$(openssl rand -hex 8)")
runtime=(--platform linux/amd64 --network "$net" --read-only --cap-drop ALL --security-opt no-new-privileges)
docker run --rm -i "${runtime[@]}" "$image" node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {existsSync,readdirSync} from 'node:fs'
import {freeAllowance} from './config.mjs'
assert.deepEqual(freeAllowance(process.env),{reply:60,guidance:15,translation:200})
assert.equal(process.platform,'linux')
assert.equal(process.arch,'x64')
assert.equal(process.versions.node.split('.')[0],'24')
assert.equal(process.getuid(),1000)
assert.equal(process.getgid(),1000)
for (const tool of ['npm', 'npx', 'yarn', 'corepack']) {
  assert.ok(!process.env.PATH.split(':').some(dir => existsSync(dir + '/' + tool)), tool)
}
assert.ok(!existsSync('/usr/local/lib/node_modules'))
for (const name of ['@apple/app-store-server-library', 'jsrsasign']) {
  assert.throws(() => import.meta.resolve(name), {code:'ERR_MODULE_NOT_FOUND'})
}
assert.equal(process.env.NODE_ENV,'production')
assert.deepEqual(readdirSync('/app').sort(),['ai.mjs','apple.mjs','config.mjs','free-allowance.json','http.mjs','node_modules',
  'package-lock.json','package.json','practice-proof.mjs','render.mjs','report.mjs','revenuecat-provider.mjs','revenuecat.mjs','server.mjs','store.mjs'])
console.log('PASS  linux/amd64, Node '+process.version+', non-root and expected application files')
JS

# Keep the TLS private key inside the disposable database. Use the same DNS
# alias as in the certificate. No bind mounts, exposed ports or outside route.
echo "POSTGRES_PASSWORD=$(openssl rand -hex 32)" > "$work/pg.env"
database=$(docker run -d --platform linux/amd64 --network "$net" --network-alias nb-db \
  --env-file "$work/pg.env" --entrypoint sh "$pg" -ec '
    openssl req -new -x509 -nodes -days 1 -newkey rsa:2048 -subj /CN=nb-db \
      -addext basicConstraints=critical,CA:TRUE -addext subjectAltName=DNS:nb-db \
      -out /tmp/nb.crt -keyout /tmp/nb.key 2>/dev/null
    chmod 600 /tmp/nb.key
    chown postgres /tmp/nb.key
    exec docker-entrypoint.sh postgres -c ssl=on -c ssl_cert_file=/tmp/nb.crt -c ssl_key_file=/tmp/nb.key')
for _ in {1..60}; do
  if docker exec "$database" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
  sleep 1
done
password=$(openssl rand -hex 32)
{
  cat Service/schema.sql Deployment/runtime.sql
  printf "ALTER ROLE nb_runtime PASSWORD '%s';\n" "$password"
} | docker exec -i "$database" psql -X -U postgres -v ON_ERROR_STOP=1 >/dev/null
{
  echo NB_STAGE=eu-staging
  echo NB_LOGIN_INGRESS=private-alb
  echo NB_EU_PROJECT_CONFIRMED=true
  echo MAX_DAILY_REQUESTS=100
  echo MAX_IN_FLIGHT=12
  echo DB_POOL=4
  echo "DATABASE_URL=postgresql://nb_runtime:$password@nb-db:5432/postgres"
  echo "PG_CA_BASE64=$(docker exec "$database" cat /tmp/nb.crt | openssl base64 -A)"
  echo "MASTER_KEY=$(openssl rand -base64 32)"
  echo OPENAI_API_KEY=synthetic
  echo APPLE_BUNDLE_ID=org.example.offline
  echo APPLE_TEAM_ID=test
  echo APPLE_SIGN_IN_KEY_ID=test
  echo "APPLE_SIGN_IN_KEY_BASE64=$(openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 | openssl base64 -A)"
} > "$work/api.env"

# Use the actual image entrypoint. Reject a misconfigured pilot before it
# listens, even if a product accidentally leaks into the environment.
function expect_startup_refusal() {
  local field="$1" reason="$2" id
  id=$(docker run -d "${runtime[@]}" --env-file "$work/api.env" -e "$field" "$image")
  api=$id
  for _ in {1..20}; do
    if [[ "$(docker inspect --format '{{.State.Running}}' "$id")" == false ]]; then break; fi
    sleep 1
  done
  [[ "$(docker inspect --format '{{.State.ExitCode}}' "$id")" == 1 ]] || { echo "Expected the pilot to refuse startup" >&2; exit 1; }
  docker logs "$id" > "$work/log" 2>&1
  grep -qF "$reason" "$work/log"
  docker rm -v "$id" >/dev/null
  api=
}
expect_startup_refusal APPLE_PRODUCT_ID=synthetic 'Remove APPLE_PRODUCT_ID'
expect_startup_refusal NB_EU_PROJECT_CONFIRMED=false 'Confirm the EU project'
expect_startup_refusal MAX_DAILY_PRACTICE=1 'Set PRACTICE_BUILDS'
expect_startup_refusal MAX_DAILY_PRACTICE=101 'cap within the global budget'
echo 'PASS  Billing, missing EU confirmation and unreviewed sponsorship blocked startup'
docker exec "$database" psql -X -U postgres -v ON_ERROR_STOP=1 \
  -c 'REVOKE INSERT ON pending_revocations FROM nb_runtime' >/dev/null
expect_startup_refusal NB_STAGE=eu-staging 'Check database binding'
docker exec "$database" psql -X -U postgres -v ON_ERROR_STOP=1 \
  -c 'GRANT INSERT ON pending_revocations TO nb_runtime' >/dev/null
echo 'PASS  Startup refused a runtime role unable to queue revocations'
docker exec "$database" psql -X -U postgres -v ON_ERROR_STOP=1 \
  -c 'REVOKE UPDATE ON login_windows FROM nb_runtime' >/dev/null
expect_startup_refusal NB_STAGE=eu-staging 'Check database binding'
docker exec "$database" psql -X -U postgres -v ON_ERROR_STOP=1 \
  -c 'GRANT UPDATE ON login_windows TO nb_runtime' >/dev/null
echo 'PASS  Startup refused missing shared counter permissions'

api=$(docker run -d "${runtime[@]}" --env-file "$work/api.env" \
  --memory 512m --cpus 0.25 --health-interval 5s --health-retries 6 "$image")
for _ in {1..40}; do
  status=$(docker inspect --format '{{.State.Health.Status}}' "$api")
  if [[ "$status" == healthy ]]; then break; fi
  sleep 1
done
docker inspect --format 'Readiness probe exit codes: {{range .State.Health.Log}}{{.ExitCode}} {{end}}' "$api"
[[ "$(docker inspect --format '{{.State.Health.Status}}' "$api")" == healthy ]] || { echo "Service did not become healthy" >&2; exit 1; }
# Like the staging target group, contact the task at its private IPv4 address.
ip=$(docker inspect --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$api")
[[ "$ip" =~ ^[0-9.]+$ ]] || { echo "Service has no private address" >&2; exit 1; }
docker run --rm -i "${runtime[@]}" -e "TASK_IP=$ip" "$image" node --input-type=module <<'JS'
import assert from 'node:assert/strict'
const call = (path,method='GET',headers={})=>fetch('http://'+process.env.TASK_IP+':8080/'+path,{method,headers,signal:AbortSignal.timeout(6000)})
assert.equal((await call('ready')).status,200)
assert.equal((await call('v1/challenge','POST')).status,400)
const response = await call('v1/challenge','POST',{'x-forwarded-for':'untrusted, 192.0.2.35'})
assert.equal(response.status,200)
assert.equal(response.headers.get('cache-control'),'no-store')
assert.equal((await response.json()).nonce.length,43)
assert.equal((await call('v1/challenge','POST',{'x-forwarded-for':'192.0.2.35'})).status,200)
assert.equal((await call('v1/assist','POST')).status,401)
assert.equal((await call('v1/practice/challenge','POST')).status,404)
assert.equal((await call('v1/practice','POST')).status,404)
JS
# The request missing its trusted source and the anonymous inference call
# must not consume sign-in attempts. The other two pass through the writer.
attempts=$(docker exec "$database" psql -XAt -U postgres -v ON_ERROR_STOP=1 \
  -c 'SELECT sum(attempts) FROM login_windows')
[[ "$attempts" == 2 ]] || { echo "Incorrect shared sign-in usage" >&2; exit 1; }
echo 'PASS  Two private challenges counted in PostgreSQL'
# A restricted pooled connection must actually be using TLS at the server.
tls=$(docker exec "$database" psql -XAt -U postgres -c \
  "SELECT bool_and(s.ssl) FROM pg_stat_ssl s JOIN pg_stat_activity a USING(pid) WHERE a.usename='nb_runtime'")
[[ "$tls" == t ]] || { echo "No active TLS connection for nb_runtime" >&2; exit 1; }
docker stop --time 15 "$api" >/dev/null
[[ "$(docker inspect --format '{{.State.ExitCode}}' "$api")" == 0 ]] || { echo "Service did not shut down cleanly" >&2; exit 1; }
echo "PASS  Private HTTP, readiness, Postgres TLS, challenge, refused anonymous request and graceful shutdown"
# A second process imports the same packaged server. Only outbound Apple and
# model responses are simulated. No test provider ships in the image.
docker run --rm -i "${runtime[@]}" --env-file "$work/api.env" --memory 512m --cpus 0.25 \
  -e BIND_ADDRESS=127.0.0.1 -e FREE_REPLIES=1 -e FREE_TRANSLATIONS=1 \
  "$image" node --input-type=module < Deployment/check-session.mjs > "$work/summary"
# The previous container exited with Apple unavailable. Check committed erasure
# before moving only this disposable database's retry deadline into the past.
function check_records() {
  local remaining
  remaining=$(docker exec "$database" psql -XAt -U postgres -v ON_ERROR_STOP=1 -c \
    "SELECT (SELECT count(*) FROM accounts), (SELECT count(*) FROM sessions),
            (SELECT count(*) FROM usage), (SELECT count(*) FROM pending_revocations), (SELECT sum(requests) FROM daily_budget)")
  [[ "$remaining" == "0|0|0|$1|5" ]] || { echo "Inconsistent account removal, retry queue or service budget" >&2; exit 1; }
}
check_records 1
docker exec -i "$database" psql -X -U postgres -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
UPDATE pending_revocations SET retry_at=now()-interval '1 minute';
-- This deliberately unreadable, expired row must be removed without delivery.
INSERT INTO pending_revocations(subject,encrypted_refresh,queued_at,retry_at)
  VALUES (decode(repeat('00',32),'hex'),decode('ff','hex'),now()-interval '8 days',now()-interval '1 minute');
SQL
docker run --rm -i "${runtime[@]}" --env-file "$work/api.env" --memory 512m --cpus 0.25 \
  -e BIND_ADDRESS=127.0.0.1 "$image" node --input-type=module >> "$work/summary" <<'JS'
import assert from 'node:assert/strict'
const delivery = Promise.withResolvers()
const timeout = setTimeout(()=>{ console.error('Recovery timed out'); process.exit(1) },30000)
timeout.unref()
let attempts = 0
globalThis.fetch = async (url,options)=>{
  attempts++
  assert.equal(String(url),'https://appleid.apple.com/auth/revoke')
  assert.equal(options.body.get('token'),'synthetic-refresh')
  delivery.resolve()
  return new Response(null,{status:200})
}
await import('./server.mjs')
await delivery.promise
assert.equal(attempts,1)
// Shutdown waits for the retry worker's acknowledgement to be committed.
process.emit('SIGTERM')
JS
check_records 0
echo 'PASS  Deletion during outage, blocked sign-in, restart, successful revocation and expiry'
# Check actual service stdout, including the final partial reporting interval.
# Do not display raw output if a future regression logs request details.
docker run --rm -i "${runtime[@]}" "$image" node --input-type=module -e '
  import assert from "node:assert/strict"
  import {readFileSync} from "node:fs"
  import {timingBounds} from "./config.mjs"
  // This fixture sends only replies and translations. Limit the allowed
  // counters to those operations and the fixed buckets in this image.
  const timings = ["reply","translation","translation_first"].map(operation=>
    [...timingBounds,"over"].map(bound=>"timing_"+operation+"_ms_"+bound))
  const allowedTiming = new Set([...timings.flat(),"timing_reply_failed","timing_translation_failed"])
  const rows = readFileSync(0,"utf8").trim().split("\n").filter(Boolean).map(line=>{
    let row
    try { row=JSON.parse(line) } catch { assert.fail("unexpected service output") }
    assert.ok(row && typeof row==="object" && !Array.isArray(row))
    assert.ok(Object.entries(row).every(([key,n])=>
      (allowedTiming.has(key) || /^(active|peak_active|http_[0-9]{3}|under_1s|under_2_5s|under_5s|over_5s|assist_incomplete|translation_interrupted|apple_revocation_(deferred|completed|expired))$/.test(key)) &&
      Number.isSafeInteger(n) && n>=0))
    return row
  })
  const total = field=>rows.reduce((sum,row)=>sum+(row[field]??0),0)
  assert.equal(rows.at(-1)?.active,0)
  // One reply succeeded, two were refunded and one hit the daily limit.
  // Only the completed translation contributes first and final timings.
  for (const fields of timings) assert.equal(fields.reduce((n,key)=>n+total(key),0),1)
  assert.equal(total("timing_reply_failed"),3)
  assert.equal(total("timing_translation_failed"),1)
  assert.equal(total("translation_interrupted"),1)
  assert.equal(total("assist_incomplete"),3)
  assert.equal(total("http_429"),1)
  assert.equal(total("http_502"),2)
  assert.equal(total("apple_revocation_deferred"),1)
  assert.equal(total("apple_revocation_completed"),1)
  assert.equal(total("apple_revocation_expired"),1)
  assert.equal(total("http_503"),1)
' < "$work/summary"
echo 'PASS  Final summary counted a truncated translation and three refunded requests'
echo 'PASS  Synthetic signed login, sales off, reply refund and limit, translation, revocation and account deletion'
echo "Local image $image"
