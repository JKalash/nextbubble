#!/bin/bash
# Fictional data only. No connection options or dump files are accepted.
set -euo pipefail
if (( $# != 0 )); then echo 'This local rehearsal takes no arguments.' >&2; exit 2; fi
unset CDPATH PGHOST PGHOSTADDR PGDATABASE PGSERVICE PGPORT PGUSER PGOPTIONS PGSSLMODE PGPASSWORD DATABASE_URL
cd "$(dirname "$0")/../Service"
umask 077
work=$(mktemp -d /tmp/nb-recovery.XXXXXXXX)

# Even nested pg_dump / pg_restore get no inherited database settings, service credentials or startup files.
isolated() { env -i PATH="$PATH" HOME="$work" LC_ALL=C "$@"; }
cleanup() {
  local result=$?
  trap - EXIT INT TERM
  if [[ -f "$work/db/postmaster.pid" ]] && ! isolated pg_ctl -D "$work/db" -m fast -w stop >/dev/null; then
    echo "Temporary database shutdown failed. Inspect $work before cleanup." >&2
    exit 1
  fi
  rm -rf -- "$work"
  exit "$result"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
isolated initdb --no-locale -E UTF8 -D "$work/db" -U nb_rehearsal --auth-local=trust --auth-host=reject >/dev/null
isolated pg_ctl -D "$work/db" -o "-h '' -p 5432 -k $work -c unix_socket_permissions=0700" \
  -l "$work/log" -w start >/dev/null

sql() { isolated psql -X -w -q -v ON_ERROR_STOP=1 -h "$work" -p 5432 -U nb_rehearsal "$@"; }
sql -d postgres <<'SQL'
CREATE DATABASE pilot_source TEMPLATE template0;
CREATE DATABASE quarantined_restore TEMPLATE template0;
REVOKE CONNECT ON DATABASE quarantined_restore FROM PUBLIC;
CREATE DATABASE clean_candidate TEMPLATE template0;
SQL
for name in pilot_source clean_candidate; do
  sql -d "$name" -f schema.sql -f ../Deployment/runtime.sql
done

isolated node --input-type=module - "$work" <<'JS'
import assert from 'node:assert/strict'
import {execFileSync} from 'node:child_process'
import {randomBytes, randomUUID} from 'node:crypto'
import pg from 'pg'
import {store} from './store.mjs'

const socket = process.argv[2]
assert.match(socket, /^\/tmp\/nb-recovery\.[A-Za-z0-9]+$/)
const owner = 'nb_rehearsal'
const connect = (database, user='nb_runtime') => new pg.Pool({
  host:socket, port:5432, database, user, ssl:false, max:2, connectionTimeoutMillis:5000
})
const source = connect('pilot_source')
const archive = connect('quarantined_restore',owner)
const candidate = connect('clean_candidate')
const master = randomBytes(32)
const limits = {global:4, free:{reply:10,guidance:2,translation:40}}
const [live, restored, clean] = [source,archive,candidate].map(pool => store(pool, master, limits))
const binding = {stage:'eu-staging',team:'synthetic',bundle:'org.example.offline'}
const fixture = subject => ({subject,refreshToken:'fake-'+subject})
const budget = async pool => (await pool.query('SELECT sum(requests)::int AS total FROM daily_budget')).rows[0].total
const rejected = async (db, token) => assert.rejects(db.account(token), {status:401, message:'sign_in'})

try {
  assert.equal((await archive.query("SELECT has_database_privilege('nb_runtime',current_database(),'CONNECT') AS allowed")).rows[0].allowed,false)
  await live.bind(binding)
  await assert.rejects(source.query('DELETE FROM service_binding'), {code:'42501'})
  await assert.rejects(source.query('UPDATE service_binding SET tag=tag'), {code:'42501'})
  assert.equal((await source.query('SELECT profile,expires_at FROM pilot_access')).rowCount,0)
  for (const statement of ['DELETE FROM pilot_access','UPDATE pilot_access SET granted_at=now()',
    'INSERT INTO pilot_access(profile,expires_at) SELECT incarnation,now() FROM accounts']) {
    await assert.rejects(source.query(statement), {code:'42501'})
  }
  const accounts = ['deleted','revoked','logged-out','active']
  const tokens = []
  for (const person of accounts) tokens.push(await live.signIn(fixture(person)))
  await live.admitLogin('198.51.100.10',300)
  assert.equal((await source.query('SELECT 1 FROM login_windows')).rowCount,1)
  const practiceKey = randomBytes(32).toString('base64')
  const intro = await live.practiceChallenge(practiceKey)
  assert.equal((await source.query('SELECT 1 FROM practice_challenges')).rowCount,1)
  const nonce = await live.challenge()
  const completeReply = async token => {
    const request = randomUUID()
    await live.reserve(token,request,'reply')
    await live.complete(await live.account(token),request)
  }
  for (const token of tokens.slice(0,3)) await completeReply(token)
  const args = ['-h',socket,'-p','5432','-U',owner,'-w','--no-owner','--no-privileges']
  const file = socket+'/fixture.dump'
  execFileSync('pg_dump',[...args,'--exclude-table-data=public.login_windows','--exclude-table-data=public.practice_challenges','--exclude-table-data=public.pilot_access','-Fc','-f',file,'pilot_source'])

  // Changes deliberately occur AFTER the backup, including one more billable reservation.
  await live.consume(nonce)
  let revoked = false
  await live.remove(tokens[0],async grant => { assert.equal(grant,'fake-deleted'); revoked = true })
  assert.ok(revoked)
  await live.revoked({subject:'revoked',occurredAt:new Date(Date.now()+1000)})
  await live.logout(tokens[2])
  await completeReply(tokens[3])
  for (const token of tokens.slice(0,3)) await rejected(live,token)
  const survivingID = (await live.account(tokens[3])).id
  assert.equal(await budget(source),4)
  console.log('PASS  Source rejects deleted, revoked and signed-out sessions')

  execFileSync('pg_restore',[...args,'--exit-on-error','--single-transaction','-d','quarantined_restore',file])
  // A local owner deliberately reproduces the hazard. No service is attached to this restore.
  await restored.bind(binding)
  assert.equal((await archive.query('SELECT 1 FROM login_windows')).rowCount,0)
  await assert.rejects(restored.consumePracticeChallenge(practiceKey,intro.challenge),{status:409})
  assert.equal((await archive.query('SELECT 1 FROM practice_challenges')).rowCount,0)
  console.log('PASS  Logical backup excludes login counters and live practice challenges')
  await assert.rejects(store(archive,randomBytes(32),limits).bind(binding),/binding mismatch/)
  for (const token of tokens) await restored.account(token)
  await restored.consume(nonce)
  assert.equal(await budget(archive),3)
  assert.equal((await archive.query('SELECT 1 FROM usage WHERE billable AND NOT pending')).rowCount,3)
  console.log('PASS  Isolated restore reproduces four stale sessions, a replayable challenge and an undercount')

  // Only reconciled aggregate totals cross the boundary. The source remains available in this fixture.
  for (const table of ['accounts','pilot_access','sessions','challenges','usage','daily_budget','login_windows','practice_keys','practice_budget','practice_challenges']) {
    assert.equal((await candidate.query('SELECT 1 FROM '+table+' LIMIT 1')).rowCount,0)
  }
  const totals = (await source.query('SELECT day::text, requests FROM daily_budget')).rows
  assert.equal(totals.length,1,'UTC day changed during rehearsal. Run again.')
  await candidate.query('INSERT INTO daily_budget(day,requests) VALUES ($1,$2)', [totals[0].day,totals[0].requests])
  assert.equal(await budget(candidate),4)
  for (const token of tokens) await rejected(clean,token)
  await assert.rejects(clean.consume(nonce),{status:401,message:'invalid_challenge'})
  console.log('PASS  Clean candidate has no account rows, rejects all prior sessions and rejects the old challenge')

  await clean.bind(binding)
  const fresh = await clean.signIn(fixture('active'))
  assert.equal((await clean.account(fresh)).id,survivingID)
  await rejected(clean,tokens[3])
  await assert.rejects(clean.reserve(fresh,randomUUID(),'reply'),{status:503,message:'capacity'})
  assert.equal(await budget(candidate),4)
  assert.equal((await candidate.query('SELECT 1 FROM usage')).rowCount,0)
  console.log('PASS  Fresh sign-in works, the old token stays invalid and the reconciled UTC cap holds')
} finally {
  await Promise.all([source.end(),archive.end(),candidate.end()])
}
JS
