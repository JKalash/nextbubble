import assert from 'node:assert/strict'
import { test } from 'node:test'
import { rootCertificates } from 'node:tls'
import { serviceConfig, freeAllowance, checkPracticeBudget, proAccounts, freeBudget } from './config.mjs'

test('private pilot allowance uses the reviewed caps and preserves explicit overrides', () => {
  const caps = {reply:60,guidance:15,translation:200}
  assert.deepEqual(freeAllowance({}), caps)
  for (const [name,kind] of [['FREE_REPLIES','reply'],['FREE_GUIDANCE','guidance'],['FREE_TRANSLATIONS','translation']]) {
    assert.deepEqual(freeAllowance({[name]:'7'}), {...caps,[kind]:7})
    for (const bad of ['', '0','-1','1.25','NaN','9007199254740992']) {
      assert.throws(()=>freeAllowance({[name]:bad}), new RegExp(name))
    }
  }
  assert.deepEqual(freeAllowance({}), caps)
})

const ca = rootCertificates.slice(0, 2).join('\n')
const stage = {
  NODE_ENV:'production', NB_STAGE:'eu-staging', NB_EU_PROJECT_CONFIRMED:'true',
  PG_CA_BASE64:Buffer.from(ca).toString('base64')
}

test('European staging requires a project attestation, a CA bundle and no store product', () => {
  const config = serviceConfig(stage)
  assert.equal(config.stage, 'eu-staging')
  assert.equal(config.productID, undefined)
  assert.equal(config.ssl.rejectUnauthorized, true)
  assert.equal(config.ssl.ca, ca)
  const reject = (key, values, pattern = new RegExp(key)) => {
    for (const value of values) assert.throws(() => serviceConfig({...stage, [key]:value}), pattern)
  }
  reject('NB_EU_PROJECT_CONFIRMED', [undefined, 'false', 'TRUE'])
  reject('APPLE_PRODUCT_ID', ['test.monthly', ''])
  for (const key of ['APPLE_STORE_KEY_FILE','APPLE_STORE_ENVIRONMENT','APPLE_STORE_APP_ID']) {
    reject(key, ['synthetic'], /Remove APPLE_STORE_/)
  }
  reject('NODE_TLS_REJECT_UNAUTHORIZED', ['0'], /TLS verification/)
  reject('PG_CA_BASE64', [undefined, '', stage.PG_CA_BASE64 + '!',
    Buffer.from(ca + '\nprivate bytes').toString('base64'),
    Buffer.from('-----BEGIN CERTIFICATE-----\nZg==\n-----END CERTIFICATE-----').toString('base64')
  ], {message:/^(Invalid PG_CA_BASE64|Missing PG_CA_BASE64 for eu-staging)$/})
})

test('Unrecognized or missing production stage cannot silently select a global provider', () => {
  for (const NB_STAGE of [undefined, '', 'eu', 'eu-staging ', 'https://other.invalid']) {
    assert.throws(() => serviceConfig({NODE_ENV:'production', NB_STAGE}), /NB_STAGE/)
  }
  assert.throws(() => serviceConfig({...stage, NB_STAGE:'global'}), /NB_STAGE/)
  assert.throws(() => serviceConfig({NB_EU_PROJECT_CONFIRMED:'true'}), /NB_STAGE/)
  assert.deepEqual(serviceConfig({NODE_ENV:'production', NB_STAGE:'global', APPLE_PRODUCT_ID:'test.monthly'}),
    {stage:'global', ssl:{rejectUnauthorized:true}, privateALB:false, productID:'test.monthly'})
})

test('Only explicit private pilot ingress enables the load balancer source', () => {
  assert.equal(serviceConfig(stage).privateALB,false)
  assert.equal(serviceConfig({...stage,NB_LOGIN_INGRESS:'private-alb'}).privateALB,true)
  assert.throws(()=>serviceConfig({NB_LOGIN_INGRESS:'private-alb'}),/NB_LOGIN_INGRESS/)
  for (const NB_LOGIN_INGRESS of ['','true','alb','any']) {
    assert.throws(()=>serviceConfig({...stage,NB_LOGIN_INGRESS}),/NB_LOGIN_INGRESS/)
  }
})

test('operator accounts require valid RevenueCat IDs and billing',()=>{
  const id='11111111-1111-4111-8111-111111111111', NB_BILLING='revenuecat-production'
  assert.equal(proAccounts({}).size,0)
  assert.equal(proAccounts({PRO_ACCOUNTS:' '}).size,0)
  assert.deepEqual([...proAccounts({NB_BILLING,PRO_ACCOUNTS:' '+id.toUpperCase()+' '})],[id])
  for (const PRO_ACCOUNTS of ['me',id+',','$RCAnonymousID:1',Array(21).fill(id).join()]) {
    assert.throws(()=>proAccounts({NB_BILLING,PRO_ACCOUNTS}),/PRO_ACCOUNTS/)
  }
  assert.throws(()=>proAccounts({PRO_ACCOUNTS:id}),/requires RevenueCat/)
  assert.equal(freeBudget(25000),20000)
  assert.equal(freeBudget(1),1)
})

test('sponsored beta requires explicit opt-in, the free app and a separate bounded budget',()=>{
  const env={NB_BETA_PRACTICE:'1',NB_STAGE:'global',APPLE_BUNDLE_ID:'com.jkalash.nextbubble'}
  const run=(change={},practice=5)=>checkPracticeBudget({...env,...change},serviceConfig({...env,...change}),{practice,global:10})
  run()
  for (const change of [{NB_BETA_PRACTICE:undefined},{NB_BETA_PRACTICE:'yes'},{NB_STAGE:undefined},
      {APPLE_BUNDLE_ID:'other'},{APPLE_PRODUCT_ID:'sku'},{NB_BILLING:'revenuecat-sandbox'}]) {
    assert.throws(()=>run(change))
  }
  assert.throws(()=>run({},11))
  assert.throws(()=>run({},0))
})
