import assert from 'node:assert/strict'
import {test} from 'node:test'
import {randomBytes,randomUUID} from 'node:crypto'
import {readFile} from 'node:fs/promises'
import pg from 'pg'
import {describe,report} from './report.mjs'

const socket = process.env.NB_TEST_SOCKET

test('An empty service reports no percentages',()=>{
  const text = describe({accounts:0,active:0,active_before:0,returned:0,active_today:0,any_limit:0,opened:0,trials:0,paying:0})
  assert.match(text,/Paying +0 +\(n\/a of accounts\)/)
  assert.doesNotMatch(text,/NaN|Infinity/)
})

test('The numbers report counts people, limits and plans',{skip:!socket},async t=>{
  const pool = new pg.Pool({host:socket,database:'postgres',options:'-c search_path=report_tests,pg_catalog'})
  await pool.query('CREATE SCHEMA report_tests')
  t.after(async ()=>{
    await pool.query('DROP SCHEMA report_tests CASCADE')
    await pool.end()
  })
  for (const name of ['schema.sql','revenuecat.sql']) await pool.query(await readFile(new URL(name,import.meta.url),'utf8'))
  const add = async (plan,period,{renews=true,expired=false,connected=true}={})=>{
    const {rows:[a]} = await pool.query('INSERT INTO accounts(subject,encrypted_refresh) VALUES ($1,$2) RETURNING id,incarnation',
      [randomBytes(32),randomBytes(32)])
    await pool.query(`INSERT INTO rc_access(profile,connected,subscription,plan,period,renews,expires_at,checked_at)
      VALUES ($1,$2,$3,$4,$5,$6,CASE WHEN $3::text IS NULL THEN NULL
        ELSE now()+CASE WHEN $7 THEN interval '-1 day' ELSE interval '1 day' END END,now())`,
      [a.incarnation,connected,plan ? randomUUID() : null,plan ?? null,period ?? null,plan ? renews : null,expired])
    return a.id
  }
  const use = (id,kind,when,billable=true,pending=false)=>pool.query(
    `INSERT INTO usage(account,request,kind,started,billable,pending) VALUES ($1,$2,$3,${when},$4,$5)`,
    [id,randomUUID(),kind,billable,pending])
  const limited = await add(), light = await add(), gone = await add(undefined,undefined,{connected:false})
  await add('weekly','paid'); await add('annual','trial',{renews:false})
  await add('annual','paid',{renews:false}); await add('monthly','paid',{expired:true})
  for (let i=0;i<2;i++) await use(limited,'translation','now()')
  await use(limited,'reply',"now()-interval '30 hours'")
  // A refund and a request in flight never count toward a limit.
  await use(light,'translation','now()'); await use(light,'translation','now()',false)
  await use(light,'translation','now()',true,true)
  await use(gone,'reply',"now()-interval '30 hours'")
  const n = await report(pool,{translation:2,reply:5,guidance:5})
  assert.deepEqual(n,{accounts:7,active:2,active_before:2,returned:1,active_today:2,translation_limit:1,reply_limit:0,
    guidance_limit:0,any_limit:1,opened:6,trials:1,trials_cancelled:1,paying:2,weekly:1,monthly:0,annual:1,leaving:1})
  assert.match(describe(n),/Reached a free limit today +1 of 2 +\(50\.0%\)/)
})
