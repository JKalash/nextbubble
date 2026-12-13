#!/bin/bash
# Real production entry point. Everything is temporary and restricted to loopback.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
unset PGHOST PGHOSTADDR PGDATABASE PGSERVICE PGPORT PGUSER PGOPTIONS PGSSLMODE PGPASSWORD
unset MAX_DAILY_PRACTICE PRACTICE_BUILDS APPLE_PRODUCT_ID NODE_EXTRA_CA_CERTS APPLE_STORE_ENVIRONMENT APPLE_STORE_APP_ID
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
export MAX_DAILY_PRACTICE=1 PRACTICE_BUILDS=272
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
const headers={'x-forwarded-for':'192.0.2.1','content-type':'application/json'}
const keyId=Buffer.alloc(32,1).toString('base64')
const practice=await fetch(origin+'/v1/practice/challenge',{method:'POST',headers,body:JSON.stringify({keyId})})
assert.equal(practice.status,200)
const nonce=await practice.json()
assert.equal(nonce.registered,false)
assert.match(nonce.challenge,/^[a-zA-Z0-9_-]{43}$/)
const payload=Buffer.from(JSON.stringify({kind:'reply',practice:'partner',scene:'friends',
  primary:'en',language:'en',draft:'',history:[]})).toString('base64')
const proof=JSON.stringify({keyId,challenge:nonce.challenge,payload,assertion:'AQ=='})
for(const expected of [403,409]){
  const rejected=await fetch(origin+'/v1/practice',{method:'POST',headers,body:proof})
  assert.equal(rejected.status,expected)
}
console.log('Production TLS rejected unsigned practice and reuse of its challenge')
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

# Check the actual runtime role with each required grant removed in turn.
for relation in pending_revocations login_windows practice_keys practice_challenges practice_budget pilot_access; do
  for permission in SELECT INSERT UPDATE DELETE; do
    if [[ "$relation" == pilot_access && "$permission" != SELECT ]]; then continue; fi
    psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 \
      -c "REVOKE $permission ON $relation FROM nb_runtime" >/dev/null
    node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
const attempt = spawnSync(process.execPath,['server.mjs'],{timeout:4000,encoding:'utf8'})
assert.equal(attempt.status,1,'incomplete runtime grants must refuse startup')
assert.ok(attempt.stderr.includes('Check database binding'))
JS
    psql -X -U nbtest -h "$work" -p "$dbport" -d postgres -v ON_ERROR_STOP=1 \
      -c "GRANT $permission ON $relation TO nb_runtime" >/dev/null
  done
  echo "Production startup refused incomplete grants on $relation"
done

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
let successes = 0, rejected = 0, unverified = 0
for (const line of reports) {
  let summary
  try { summary = JSON.parse(line) } catch { assert.fail('unexpected output during the TLS check') }
  assert.ok(Object.entries(summary).every(([key,n])=>
    ['active','peak_active','http_200','http_400','http_401','http_403','http_409','sponsored_unverified','under_1s','under_2_5s','under_5s','over_5s'].includes(key) &&
    Number.isSafeInteger(n) && n>=0))
  successes += summary.http_200 ?? 0
  rejected += summary.http_401 ?? 0
  unverified += summary.sponsored_unverified ?? 0
}
assert.equal(successes,3)
assert.equal(rejected,1)
assert.equal(unverified,2)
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
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createInterface} from 'node:readline'
// Stop the real process once its sweep has failed. Timing shutdown from
// module import races the database and hides the reason for a timeout.
const child = spawn(process.execPath,['--no-deprecation','server.mjs'])
const closed = once(child,'close')
let noisy = false, reported = false, drained = false
child.stderr.on('data',()=>{ noisy = true })
const timeout = setTimeout(()=>child.kill('SIGKILL'),7000)
createInterface({input:child.stdout}).on('line',line=>{
  if (!reported && line === '{"apple_revocation_queue_error":1}') {
    reported = true
    child.kill('SIGTERM')
  } else if (reported && !drained && line === '{"active":0,"peak_active":0}') {
    drained = true
  } else {
    noisy = true
  }
})
const [status,signal] = await closed
clearTimeout(timeout)
assert.equal(status,0,'sweep check stopped '+(reported ? 'during shutdown' : 'before reporting')+' ('+(signal ?? status)+')')
assert.ok(reported && drained && !noisy,'expected only the sweep error count and idle shutdown summary')
console.log('A failed revocation sweep reported a numeric error without database details')
JS

# The opt-in billing process must start under the actual runtime grants in
# a separate database. A TEST event exercises the route without vendor I/O.
createdb -U nbtest -h "$work" -p "$dbport" purchaseqa
psql -X -U nbtest -h "$work" -p "$dbport" -d purchaseqa -v ON_ERROR_STOP=1 \
  -f schema.sql -f revenuecat.sql -f ../Deployment/runtime.sql \
  -c 'GRANT SELECT, INSERT, UPDATE, DELETE ON rc_access, rc_events, rc_erasures TO nb_runtime' \
  -c 'GRANT SELECT, UPDATE ON rc_limits TO nb_runtime' >/dev/null
unset NB_EU_PROJECT_CONFIRMED NB_LOGIN_INGRESS MAX_DAILY_PRACTICE PRACTICE_BUILDS
export DATABASE_URL="postgresql://nb_runtime:$(cat "$work/runtime")@127.0.0.1:$dbport/purchaseqa"
export NB_STAGE=global NB_BILLING=revenuecat-sandbox PORT="$(port)" MASTER_KEY="$(openssl rand -base64 32)"
export REVENUECAT_PROJECT_ID=projfixture REVENUECAT_APP_ID=appfixture REVENUECAT_ENTITLEMENT_ID=entlfixture
export REVENUECAT_MONTHLY_PRODUCT_ID=prodmonth REVENUECAT_ANNUAL_PRODUCT_ID=prodyear
export REVENUECAT_MONTHLY_SKU=test.month REVENUECAT_ANNUAL_SKU=test.year
export REVENUECAT_SECRET_KEY="sk_$(openssl rand -hex 32)" REVENUECAT_WEBHOOK_SECRET="$(openssl rand -hex 32)"
node server.mjs >"$work/qaout" 2>"$work/qaerr" &
pid=$!
node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {setTimeout as delay} from 'node:timers/promises'
const origin = 'http://127.0.0.1:'+process.env.PORT
for (let i=0;i<60;i++) {
  if (await fetch(origin+'/ready').then(r=>r.ok).catch(()=>false)) break
  await delay(100)
}
const body=JSON.stringify({api_version:'1.0',event:{id:'fixture',app_id:'appfixture',environment:'SANDBOX',type:'TEST'}})
const post=async(path,key)=>fetch(origin+'/v1/'+path,{method:'POST',body,
  headers:{'content-type':'application/json',authorization:'Bearer '+key}})
assert.equal((await post('revenuecat-events','incorrect')).status,401)
assert.equal((await post('revenuecat-events',process.env.REVENUECAT_WEBHOOK_SECRET)).status,200)
assert.equal((await post('billing/refresh',process.env.REVENUECAT_WEBHOOK_SECRET)).status,401)
JS
kill -TERM "$pid"
wait "$pid"
pid=
echo "Sandbox booted separately over TLS and kept webhook and account credentials distinct"

# Exercise the separate cleanup process against the existing QA binding.
# A stub transport prevents all vendor traffic, including on unexpected paths.
printf 'sk_%s\n' "$(openssl rand -hex 32)" > "$work/erase"
export NB_QA_ERASURE_KEY_FILE="$work/erase"
node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {runBatch} from './erase-qa.mjs'
import {randomBytes} from 'node:crypto'
const {env}=process
const args=['--erase-isolated-qa',env.REVENUECAT_PROJECT_ID]
let calls=0
const fake=async()=>{calls++; throw Error('unexpected request')}
const web=spawnSync(process.execPath,['server.mjs'],{timeout:5000,encoding:'utf8'})
assert.equal(web.status,1)
assert.ok(web.stderr.includes('Remove the erasure credential'))
await assert.rejects(runBatch(env,[],fake))
await assert.rejects(runBatch(env,[args[0],'projwrong'],fake))
await assert.rejects(runBatch({...env,MASTER_KEY:randomBytes(32).toString('base64')},args,fake))
await assert.rejects(runBatch({...env,APPLE_BUNDLE_ID:'wrong'},args,fake))
assert.deepEqual(await runBatch(env,args,fake),{confirmed:0,waiting:0,review:0,deferred:0,remaining:0,held:0})
assert.equal(calls,0)
console.log('QA cleanup checked the database binding, isolated the credential and made no vendor requests')
JS

node --input-type=module <<'JS'
import assert from 'node:assert/strict'
import pg from 'pg'
import {runBatch} from './erase-qa.mjs'
import {serviceConfig,decodeSecret} from './config.mjs'
import {store} from './store.mjs'
import {sandboxBilling,sandboxConfig} from './revenuecat.mjs'
import {readFile} from 'node:fs/promises'
const {env}=process
const config=sandboxConfig(env)
const pool=new pg.Pool({connectionString:env.DATABASE_URL,ssl:serviceConfig(env).ssl})
const billing=sandboxBilling(pool,config,async()=>assert.fail('unexpected verification'))
const db=store(pool,decodeSecret(env.MASTER_KEY,'MASTER_KEY'),{revenueCat:billing,salesEnabled:false})
try {
  const token=await db.signIn({subject:'temporary-fixture',refreshToken:'synthetic'})
  const {billingCustomerID:id}=await billing.connect((await db.account(token)).incarnation)
  await db.remove(token,async()=>{})
  const args=['--erase-isolated-qa',config.projectID]
  const origin='https://api.revenuecat.com/v2/projects/'+config.projectID+'/customers'
  const secret=(await readFile(env.NB_QA_ERASURE_KEY_FILE,'utf8')).trim()
  await assert.rejects(runBatch({...env,REVENUECAT_SECRET_KEY:secret},args,fetchStub),/Independent/)
  let deletes=0, reads=0
  async function fetchStub(url,options) {
    assert.equal(options.headers.authorization,'Bearer '+secret)
    assert.equal(options.redirect,'error')
    if (options.method==='DELETE') {
      assert.equal(url,origin+'/'+id)
      deletes++
      return Response.json({object:'customer',id,deleted_at:Date.now()})
    }
    reads++
    if (url===origin+'/'+id) {
      return deletes ? Response.json({object:'error',type:'resource_missing',retryable:false},{status:404}) :
        Response.json({object:'customer',id,project_id:config.projectID})
    }
    return Response.json({object:'list',items:[],next_page:null})
  }
  const execute=async(settings=env)=>{
    await pool.query('UPDATE rc_erasures SET retry_at=now()')
    return runBatch(settings,args,fetchStub)
  }
  // With a 20 RPM ceiling the required burst is one and the default
  // would allow 24. A crowded ledger must defer before any vendor call.
  await pool.query("UPDATE rc_limits SET scheduled_until=now()+interval '3.2 seconds' WHERE domain='customer'")
  const refused=await execute({...env,REVENUECAT_CUSTOMER_RPM:'20'})
  assert.equal(refused.deferred,1)
  assert.equal(reads+deletes,0)
  await pool.query("UPDATE rc_limits SET scheduled_until='-infinity' WHERE domain='customer'")
  // At 80 RPM a five-call job needs pacing to fit the four-slot burst.
  const limited={...env,REVENUECAT_CUSTOMER_RPM:'80'}
  const first=await execute(limited)
  assert.equal(first.waiting,1)
  assert.equal(first.remaining,1)
  const second=await execute(limited)
  assert.equal(second.confirmed,1)
  assert.equal(second.remaining,0)
  assert.equal(deletes,1)
  assert.equal(reads,6)
  console.log('QA simulated one deletion and independently confirmed absence after restart')
} finally { await pool.end() }
JS
