// Read-only business numbers from rows the service already keeps. Totals only:
// never prints or selects a customer ID, Apple subject, request ID or message.
// In the Render shell: node report.mjs
import pg from 'pg'
import {freeAllowance,serviceConfig} from './config.mjs'

const share = (part,whole)=>whole ? `${(100*part/whole).toFixed(1)}%` : 'n/a'

export async function report(db,free) {
  // Usage rows are erased after 48 hours, so compare the last two whole windows.
  const {rows:[use]} = await db.query(`WITH recent AS (
      SELECT account,kind,started,billable,pending FROM usage
      WHERE started>statement_timestamp()-interval '48 hours'
    ), today AS (
      SELECT account,count(*) FILTER(WHERE kind='reply') AS reply,
        count(*) FILTER(WHERE kind='guidance') AS guidance,
        count(*) FILTER(WHERE kind='translation') AS translation
      FROM recent WHERE billable AND NOT pending AND started>=date_trunc('day',statement_timestamp(),'UTC')
      GROUP BY account
    )
    SELECT (SELECT count(*)::int FROM accounts) AS accounts,
      (SELECT count(DISTINCT account)::int FROM recent WHERE started>statement_timestamp()-interval '24 hours') AS active,
      (SELECT count(DISTINCT account)::int FROM recent WHERE started<=statement_timestamp()-interval '24 hours') AS active_before,
      (SELECT count(*)::int FROM (SELECT account FROM recent GROUP BY account
        HAVING min(started)<=statement_timestamp()-interval '24 hours'
          AND max(started)>statement_timestamp()-interval '24 hours') both_days) AS returned,
      (SELECT count(*)::int FROM today) AS active_today,
      (SELECT count(*)::int FROM today WHERE translation>=$1) AS translation_limit,
      (SELECT count(*)::int FROM today WHERE reply>=$2) AS reply_limit,
      (SELECT count(*)::int FROM today WHERE guidance>=$3) AS guidance_limit,
      (SELECT count(*)::int FROM today WHERE translation>=$1 OR reply>=$2 OR guidance>=$3) AS any_limit`,
    [free.translation,free.reply,free.guidance])
  const {rows:[plans]} = await db.query(`SELECT count(*) FILTER(WHERE connected)::int AS opened,
      count(*) FILTER(WHERE live AND period='trial')::int AS trials,
      count(*) FILTER(WHERE live AND period='trial' AND renews=false)::int AS trials_cancelled,
      count(*) FILTER(WHERE live AND period<>'trial')::int AS paying,
      count(*) FILTER(WHERE live AND period<>'trial' AND plan='weekly')::int AS weekly,
      count(*) FILTER(WHERE live AND period<>'trial' AND plan='monthly')::int AS monthly,
      count(*) FILTER(WHERE live AND period<>'trial' AND plan='annual')::int AS annual,
      count(*) FILTER(WHERE live AND period<>'trial' AND renews=false)::int AS leaving
    FROM (SELECT *,subscription IS NOT NULL AND expires_at>statement_timestamp() AS live FROM rc_access) p`)
  return {...use,...plans}
}

export function describe(n) {
  return [
    `Accounts now                     ${n.accounts}`,
    `Used AI in the last 24 hours     ${n.active}  (24 hours before: ${n.active_before})`,
    `Came back from the day before    ${n.returned}  (${share(n.returned,n.active_before)})`,
    `Reached a free limit today       ${n.any_limit} of ${n.active_today}  (${share(n.any_limit,n.active_today)})`,
    `  translations ${n.translation_limit} · replies ${n.reply_limit} · second opinions ${n.guidance_limit}`,
    `Checked plans or a purchase      ${n.opened}  (${share(n.opened,n.accounts)} of accounts)`,
    `On a trial                       ${n.trials}  (${n.trials_cancelled} won’t renew)`,
    `Paying                           ${n.paying}  (${share(n.paying,n.accounts)} of accounts)`,
    `  weekly ${n.weekly} · monthly ${n.monthly} · annual ${n.annual} · won’t renew ${n.leaving}`
  ].join('\n')
}

if (import.meta.main) {
  try {
    const env = process.env
    const db = new pg.Client({connectionString:env.DATABASE_URL,ssl:serviceConfig(env).ssl,
      connectionTimeoutMillis:10000,statement_timeout:20000})
    await db.connect()
    try {
      // A read-only transaction also works through a connection pooler.
      await db.query('BEGIN READ ONLY')
      console.log(describe(await report(db,freeAllowance(env))))
    } finally { await db.end() }
  } catch {
    console.error('Report unavailable. Run it in the service shell, with the same settings as the API.')
    process.exitCode = 1
  }
}
