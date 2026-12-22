import assert from 'node:assert/strict'
import {createPublicKey, generateKeyPairSync, verify} from 'node:crypto'
import {readFileSync} from 'node:fs'
import test from 'node:test'
import {client, submit, token} from './submit-review.mjs'

const read = name => JSON.parse(readFileSync(new URL('../docs/' + name, import.meta.url), 'utf8'))
const notes = read('release-notes.json')['1.1']
const listing = read('store-listing.json')

// A small stand-in for Apple's service that remembers what was sent.
function apple(change = {}) {
  const state = {
    processing: ['PROCESSING', 'VALID'],
    versions: [{id:'v1', attributes:{versionString:'1.0', appVersionState:'READY_FOR_DISTRIBUTION'}}],
    locales: ['en-US', 'es-ES', 'fr-FR', 'de-DE', 'it', 'pt-PT'],
    submissions: [], items: [], betaReviews: [], writes: [], ...change
  }
  const api = async (method, path, data) => {
    const route = path.split('?')[0]
    if (method === 'GET') {
      if (route === 'v1/builds') return [{id:'b', attributes:{processingState:state.processing.length > 1 ? state.processing.shift() : state.processing[0], expired:false}}]
      if (route.endsWith('/appStoreVersions')) return state.versions
      if (route.endsWith('/betaBuildLocalizations')) return []
      if (route === 'v1/betaGroups') return [
        {id:'in', attributes:{name:'Internal Testing', isInternalGroup:true, hasAccessToAllBuilds:false}},
        {id:'out', attributes:{name:'Website Beta', isInternalGroup:false}}]
      if (route === 'v1/betaAppReviewSubmissions') return state.betaReviews
      if (route.endsWith('/appStoreVersionLocalizations')) return state.locales.map(locale => ({id:locale, attributes:{locale, description:state.empty?.includes(locale) ? null : 'Live text'}}))
      if (route.endsWith('/appInfos')) return [{id:'live', attributes:{state:'READY_FOR_DISTRIBUTION'}}, {id:'draft', attributes:{state:'PREPARE_FOR_SUBMISSION'}}]
      if (route === 'v1/appInfos/draft/appInfoLocalizations') return state.locales.map(locale => ({attributes:{locale}}))
      if (route === 'v1/reviewSubmissions') return state.submissions
      if (route.endsWith('/items')) return state.items
    } else {
      state.writes.push([method, route, data])
      if (route === 'v1/appStoreVersions') {
        const entry = {id:'v2', attributes:{versionString:data.attributes.versionString, appVersionState:'PREPARE_FOR_SUBMISSION'}}
        state.versions.push(entry)
        return entry
      }
      if (route === 'v1/reviewSubmissions') return {id:'s', attributes:{state:'READY_FOR_REVIEW'}}
      if (route === 'v1/reviewSubmissions/s') return {id:'s', attributes:{state:'WAITING_FOR_REVIEW'}}
      return {}
    }
    throw new Error('Unexpected ' + method + ' ' + path)
  }
  return {state, api}
}
const run = (fake, extra) => submit({version:'1.1', build:'331', notes, ...extra}, fake.api, {log() {}, wait: async () => {}, tries:3})
const sent = (fake, route) => fake.state.writes.filter(w => w[1] === route)

test('creates, fills and submits a held version', async () => {
  const fake = apple()
  assert.equal(await run(fake), 'WAITING_FOR_REVIEW')
  assert.equal(sent(fake, 'v1/appStoreVersions')[0][2].attributes.releaseType, 'MANUAL')
  assert.equal(sent(fake, 'v1/appStoreVersions/v2')[0][2].relationships.build.data.id, 'b')
  assert.equal(sent(fake, 'v1/appStoreVersionLocalizations/es-ES')[0][2].attributes.whatsNew, notes.es)
  assert.equal(sent(fake, 'v1/betaGroups/in/relationships/builds').length, 1)
  assert.equal(sent(fake, 'v1/betaGroups/out/relationships/builds').length, 0)
  assert.equal(sent(fake, 'v1/betaAppReviewSubmissions').length, 0)
  assert.deepEqual(fake.state.writes.at(-1)[2].attributes, {submitted:true})
})

test('adds missing store languages and keeps existing text', async () => {
  const fake = apple({locales:['en-US', 'es-ES', 'it', 'de-DE'], empty:['it']})
  await run(fake, {listing})
  assert.deepEqual(sent(fake, 'v1/appInfoLocalizations').map(w => w[2].attributes.locale), ['fr-FR', 'pt-BR'])
  assert.deepEqual(sent(fake, 'v1/appStoreVersionLocalizations').map(w => w[2].attributes.locale), ['fr-FR', 'pt-BR'])
  assert.equal(sent(fake, 'v1/appStoreVersionLocalizations/it')[0][2].attributes.description, listing.it.description)
  assert(sent(fake, 'v1/appStoreVersionLocalizations/de-DE').every(w => !w[2].attributes.description))
})

test('store pages fit Apple’s limits', () => {
  const limits = {name:30, subtitle:30, keywords:100, promotionalText:170, description:4000}
  for (const [locale, page] of Object.entries(listing)) {
    assert.deepEqual(Object.keys(page).sort(), Object.keys(limits).sort())
    for (const [field, limit] of Object.entries(limits)) assert(page[field] && [...page[field]].length <= limit, `${locale} ${field}`)
    const words = page.keywords.split(',')
    assert(words.every(w => w && w === w.trim()) && new Set(words).size === words.length)
    assert(/nextbubble\.app\/privacy/.test(page.description) && /stdeula/.test(page.description))
  }
})

test('the public beta is a separate choice', async () => {
  const fake = apple()
  await run(fake, {publicBeta:true})
  assert.equal(sent(fake, 'v1/betaGroups/out/relationships/builds').length, 1)
  assert.equal(sent(fake, 'v1/betaAppReviewSubmissions').length, 1)
})

test('a repeated run leaves a version in review alone', async () => {
  const fake = apple()
  fake.state.versions.push({id:'v2', attributes:{versionString:'1.1', appVersionState:'WAITING_FOR_REVIEW'}})
  assert.equal(await run(fake), 'WAITING_FOR_REVIEW')
  assert(!fake.state.writes.some(w => /appStoreVersion|reviewSubmission/.test(w[1])))
})

test('stops before submitting anything unexpected', async () => {
  for (const [change, message] of [
    [{processing:['INVALID']}, /rejected/],
    [{processing:['PROCESSING']}, /still not ready/],
    [{versions:[{id:'x', attributes:{versionString:'1.0.1', appVersionState:'PREPARE_FOR_SUBMISSION'}}]}, /Finish version 1.0.1/],
    [{locales:['en-US', 'ja']}, /release notes for ja/],
    [{submissions:[{id:'s', attributes:{state:'UNRESOLVED_ISSUES'}}]}, /Another submission/],
    [{submissions:[{id:'s', attributes:{state:'READY_FOR_REVIEW'}}], items:[{relationships:{}}]}, /other items/]
  ]) {
    const fake = apple(change)
    await assert.rejects(run(fake), message)
    assert(!fake.state.writes.some(w => w[2].attributes?.submitted))
  }
})

test('signs requests and reports Apple’s reasons without the key', async () => {
  const pair = generateKeyPairSync('ec', {namedCurve:'P-256'})
  const credentials = {keyID:'K', issuerID:'I', key:pair.privateKey.export({type:'pkcs8', format:'pem'})}
  const [head, body, signature] = token(credentials).split('.')
  assert(verify('sha256', Buffer.from(head + '.' + body), {key:createPublicKey(pair.publicKey.export({type:'spki', format:'pem'})), dsaEncoding:'ieee-p1363'}, Buffer.from(signature, 'base64url')))
  const api = client(credentials, async () => new Response(JSON.stringify({errors:[{code:'STATE_ERROR', detail:'Not ready',
    meta:{associatedErrors:{'/v1/x':[{code:'REQUIRED', detail:'Add a screenshot'}]}}}]}), {status:409}))
  await assert.rejects(api('PATCH', 'v1/x', {}), error => /Not ready[\s\S]*Add a screenshot/.test(error.message) && !error.message.includes(signature))
})
