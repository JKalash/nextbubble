// Send an uploaded build to TestFlight and App Review through Apple's API.
// Usage: node scripts/submit-review.mjs VERSION BUILD [--public-beta]
// Every step looks for earlier work first, so an interrupted run can be repeated.
import {createPrivateKey, sign} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {setTimeout as sleep} from 'node:timers/promises'
import {fileURLToPath} from 'node:url'

const APP = '6846670555'
const PUBLIC_GROUP = 'Website Beta'
const INTERNAL_GROUP = 'Internal Testing'
const need = (condition, message) => { if (!condition) throw new Error(message) }

export function token({keyID, issuerID, key}, now = Date.now()) {
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url')
  const iat = Math.floor(now / 1000)
  const body = encode({alg:'ES256', kid:keyID, typ:'JWT'}) + '.' +
    encode({iss:issuerID, iat, exp:iat + 900, aud:'appstoreconnect-v1'})
  return body + '.' + sign('sha256', Buffer.from(body),
    {key:createPrivateKey(key), dsaEncoding:'ieee-p1363'}).toString('base64url')
}

export function client(credentials, request = fetch) {
  return async function api(method, path, data) {
    const response = await request('https://api.appstoreconnect.apple.com/' + path, {
      method,
      headers: {authorization:'Bearer ' + token(credentials), 'content-type':'application/json'},
      body: data === undefined ? undefined : JSON.stringify({data}),
      signal: AbortSignal.timeout(60_000)
    })
    const text = await response.text()
    if (!response.ok) {
      let detail = text.slice(0, 500)
      try {
        detail = JSON.parse(text).errors.flatMap(e => [e, ...Object.values(e.meta?.associatedErrors ?? {}).flat()])
          .map(e => [e.code, e.detail ?? e.title].filter(Boolean).join(': ')).join('\n')
      } catch {}
      throw Object.assign(new Error(`${method} ${path.split('?')[0]} returned ${response.status}\n${detail}`), {status:response.status})
    }
    return text ? JSON.parse(text).data : undefined
  }
}

const link = (type, id) => ({data:{type, id}})

// Add store languages that do not exist yet. Text already in App Store Connect
// stays as it is, so an edit made there is never overwritten.
async function addLanguages(versionID, listing, text, api, log) {
  if (!Object.keys(listing).length) return
  const infos = await api('GET', `v1/apps/${APP}/appInfos`)
  const info = infos.find(i => !['READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'REPLACED_WITH_NEW_INFO'].includes(i.attributes.state ?? i.attributes.appStoreState))
  need(info, 'No editable app information')
  const names = (await api('GET', `v1/appInfos/${info.id}/appInfoLocalizations?limit=50`)).map(l => l.attributes.locale)
  for (const [locale, {name, subtitle}] of Object.entries(listing)) {
    if (!names.includes(locale)) await api('POST', 'v1/appInfoLocalizations', {type:'appInfoLocalizations',
      attributes:{locale, name, subtitle, privacyPolicyUrl:'https://nextbubble.app/privacy'}, relationships:{appInfo:link('appInfos', info.id)}})
  }
  // Apple may create the version's page along with the name. Fill only an empty one.
  const pages = await api('GET', `v1/appStoreVersions/${versionID}/appStoreVersionLocalizations?limit=50`)
  for (const [locale, {description, keywords, promotionalText}] of Object.entries(listing)) {
    const page = pages.find(p => p.attributes.locale === locale)
    if (page?.attributes.description) continue
    const attributes = {description, keywords, promotionalText, whatsNew:text(locale), supportUrl:'https://nextbubble.app/', marketingUrl:'https://nextbubble.app/'}
    if (page) await api('PATCH', `v1/appStoreVersionLocalizations/${page.id}`, {type:'appStoreVersionLocalizations', id:page.id, attributes})
    else await api('POST', 'v1/appStoreVersionLocalizations', {type:'appStoreVersionLocalizations',
      attributes:{locale, ...attributes}, relationships:{appStoreVersion:link('appStoreVersions', versionID)}})
    log(`Added the store page: ${locale}`)
  }
}

export async function submit({version, build:number, notes, listing = {}, publicBeta = false}, api, {log = console.log, wait = sleep, tries = 60} = {}) {
  need(/^\d+\.\d+(\.\d+)?$/.test(version) && /^[1-9]\d{0,3}$/.test(number), 'Expected a version such as 1.1 and a build number')
  let build
  for (let attempt = 0; ; attempt++) {
    build = (await api('GET', `v1/builds?filter[app]=${APP}&filter[version]=${number}&filter[preReleaseVersion.version]=${version}&filter[preReleaseVersion.platform]=IOS&limit=2`))[0]
    const state = build?.attributes.processingState
    if (state === 'VALID') break
    need(!['FAILED', 'INVALID'].includes(state), `Apple rejected build ${number} while processing it: ${state}`)
    need(attempt < tries, `Build ${number} is still not ready. Run this again later.`)
    log(`Waiting for Apple to process build ${number}: ${state ?? 'not listed yet'}`)
    await wait(30_000)
  }
  need(!build.attributes.expired, 'This build has expired')
  log(`Build ${version} (${number}) is processed`)

  // Resolve the text for every store language before changing anything.
  const versions = await api('GET', `v1/apps/${APP}/appStoreVersions?filter[platform]=IOS&limit=20`)
  const text = locale => {
    const value = notes[locale.split('-')[0]]
    need(value, `Add release notes for ${locale}`)
    return value
  }
  let entry = versions.find(v => v.attributes.versionString === version)
  const state = v => v.attributes.appVersionState ?? v.attributes.appStoreState
  const pending = versions.find(v => v !== entry &&
    !['READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'REPLACED_WITH_NEW_VERSION', 'REMOVED_FROM_SALE', 'DEVELOPER_REMOVED_FROM_SALE'].includes(state(v)))
  need(!pending, `Finish version ${pending?.attributes.versionString} first. It is ${pending && state(pending)}.`)

  // TestFlight
  const beta = await api('GET', `v1/builds/${build.id}/betaBuildLocalizations`)
  const english = beta.find(b => b.attributes.locale === 'en-US')
  if (english) await api('PATCH', `v1/betaBuildLocalizations/${english.id}`, {type:'betaBuildLocalizations', id:english.id, attributes:{whatsNew:notes.en}})
  else await api('POST', 'v1/betaBuildLocalizations', {type:'betaBuildLocalizations', attributes:{locale:'en-US', whatsNew:notes.en}, relationships:{build:link('builds', build.id)}})
  const groups = await api('GET', `v1/betaGroups?filter[app]=${APP}&limit=200`)
  for (const name of [INTERNAL_GROUP, ...(publicBeta ? [PUBLIC_GROUP] : [])]) {
    const group = groups.find(g => g.attributes.name === name)
    need(group && group.attributes.isInternalGroup === (name === INTERNAL_GROUP), `Expected the ${name} group in TestFlight`)
    if (!group.attributes.hasAccessToAllBuilds) await api('POST', `v1/betaGroups/${group.id}/relationships/builds`, [{type:'builds', id:build.id}])
    log(`TestFlight: available to ${name}${publicBeta && name === PUBLIC_GROUP ? ' after beta review' : ''}`)
  }
  if (publicBeta) {
    const reviews = await api('GET', `v1/betaAppReviewSubmissions?filter[build]=${build.id}`)
    if (!reviews.length) await api('POST', 'v1/betaAppReviewSubmissions', {type:'betaAppReviewSubmissions', relationships:{build:link('builds', build.id)}})
    log('TestFlight: submitted for beta review')
  }

  // App Review. Hold the approved version until the operator releases it.
  if (!entry) {
    entry = await api('POST', 'v1/appStoreVersions', {type:'appStoreVersions',
      attributes:{platform:'IOS', versionString:version, releaseType:'MANUAL'}, relationships:{app:link('apps', APP)}})
    log(`Created version ${version}`)
  }
  if (['WAITING_FOR_REVIEW', 'IN_REVIEW'].includes(state(entry))) {
    log(`Version ${version} is already with App Review: ${state(entry)}`)
    return state(entry)
  }
  need(['PREPARE_FOR_SUBMISSION', 'READY_FOR_REVIEW', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED', 'INVALID_BINARY'].includes(state(entry)),
    `Version ${version} cannot be submitted. It is ${state(entry)}.`)
  await api('PATCH', `v1/appStoreVersions/${entry.id}`, {type:'appStoreVersions', id:entry.id,
    attributes:{releaseType:'MANUAL'}, relationships:{build:link('builds', build.id)}})
  await addLanguages(entry.id, listing, text, api, log)
  const localizations = await api('GET', `v1/appStoreVersions/${entry.id}/appStoreVersionLocalizations?limit=50`)
  need(localizations.length, 'The version has no store languages')
  const updates = localizations.map(l => [l, text(l.attributes.locale)])
  for (const [l, whatsNew] of updates)
    await api('PATCH', `v1/appStoreVersionLocalizations/${l.id}`, {type:'appStoreVersionLocalizations', id:l.id, attributes:{whatsNew}})
  log(`Release notes: ${localizations.map(l => l.attributes.locale).join(', ')}`)

  const open = await api('GET', `v1/reviewSubmissions?filter[app]=${APP}&filter[platform]=IOS&filter[state]=READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES`)
  need(open.every(s => s.attributes.state === 'READY_FOR_REVIEW'), 'Another submission is open. Check App Review in App Store Connect.')
  const submission = open[0] ?? await api('POST', 'v1/reviewSubmissions', {type:'reviewSubmissions', attributes:{platform:'IOS'}, relationships:{app:link('apps', APP)}})
  const items = await api('GET', `v1/reviewSubmissions/${submission.id}/items?include=appStoreVersion&limit=50`)
  // An unfinished draft may hold something the operator did not mean to send.
  need(items.every(i => i.relationships?.appStoreVersion?.data?.id === entry.id), 'The draft submission holds other items. Check it in App Store Connect.')
  if (!items.length) await api('POST', 'v1/reviewSubmissionItems', {type:'reviewSubmissionItems',
    relationships:{reviewSubmission:link('reviewSubmissions', submission.id), appStoreVersion:link('appStoreVersions', entry.id)}})
  const sent = await api('PATCH', `v1/reviewSubmissions/${submission.id}`, {type:'reviewSubmissions', id:submission.id, attributes:{submitted:true}})
  log(`App Review: ${sent.attributes.state}. Release it by hand after approval.`)
  return sent.attributes.state
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [version, build, ...rest] = process.argv.slice(2)
  try {
    need(version && build && rest.every(r => r === '--public-beta'), 'Usage: node scripts/submit-review.mjs VERSION BUILD [--public-beta]')
    const credentials = {keyID:process.env.ASC_KEY_ID?.trim(), issuerID:process.env.ASC_ISSUER_ID?.trim(), key:process.env.ASC_KEY_P8?.trim()}
    need(Object.values(credentials).every(Boolean), 'Set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8')
    const read = name => JSON.parse(readFileSync(new URL('../docs/' + name, import.meta.url), 'utf8'))
    const notes = read('release-notes.json')[version]
    need(notes, `Add ${version} to docs/release-notes.json`)
    await submit({version, build, notes, listing:read('store-listing.json'), publicBeta:rest.includes('--public-beta')}, client(credentials))
  } catch (error) {
    console.error('FAIL  ' + error.message)
    process.exitCode = 1
  }
}
