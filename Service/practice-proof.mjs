import { X509Certificate } from 'node:crypto'
import { decode } from 'cbor2'
import { verifyAssertion, verifyAttestation } from 'node-app-attest'
import { Failure, practiceCompletion, requireInput } from './ai.mjs'

const cbor = bytes => decode(bytes,{maxDepth:12,rejectDuplicateKeys:true})
const reject = () => { throw new Failure(403,'practice_proof') }

function binary(text,limit) {
  requireInput(typeof text==='string' && text.length>0 && text.length<=4*Math.ceil(limit/3))
  const bytes=Buffer.from(text,'base64')
  requireInput(bytes.length<=limit && bytes.toString('base64')===text)
  return bytes
}

function key(value) {
  requireInput(binary(value,32).length===32)
  return value
}

export function challengeKey(input) {
  requireInput(Object.keys(input).length===1)
  return key(input.keyId)
}

// The outer envelope, installation proof and challenge never reach the provider.
// Preserve the exact signed bytes, including whitespace and Unicode normalization.
export function practiceEnvelope(envelope) {
  requireInput(Object.keys(envelope).every(k=>['keyId','challenge','payload','attestation','assertion'].includes(k)))
  const keyId=key(envelope.keyId), {challenge}=envelope
  requireInput(typeof challenge==='string' && /^[A-Za-z0-9_-]{43}$/.test(challenge))
  const bytes=binary(envelope.payload,65536)
  const assertion=binary(envelope.assertion,4096)
  const attestation=envelope.attestation===undefined ? undefined : binary(envelope.attestation,32768)
  let input
  try { input=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes)) }
  catch { throw new Failure(400,'invalid_json') }
  const body=practiceCompletion(input)
  const payload=Buffer.concat([Buffer.from('NextBubble.practice.v1\n'+challenge+'\n'),bytes])
  return {keyId,challenge,payload,assertion,attestation,input,body}
}

// This endpoint is for opted-in TestFlight and App Store builds. Require a reviewed
// distribution build and never trust a developer key or the client's own build number.
export function practiceVerifier({APPLE_TEAM_ID,APPLE_BUNDLE_ID,PRACTICE_BUILDS}) {
  // Either a list of reviewed builds ("272,273") or a minimum ("305+") so
  // each new build works without editing the service settings.
  const minimum=/^([1-9]\d{0,8})\+$/.exec(PRACTICE_BUILDS??'')?.[1]
  if(!APPLE_TEAM_ID || !APPLE_BUNDLE_ID ||
     (!minimum && !/^[1-9]\d{0,8}(?:,[1-9]\d{0,8}){0,9}$/.test(PRACTICE_BUILDS??''))){
    throw new Error('Set PRACTICE_BUILDS to reviewed build numbers or a minimum such as 305+')
  }
  const listed=minimum ? null : PRACTICE_BUILDS.split(',')
  const allowed=build => typeof build==='string' && /^[1-9]\d{0,8}$/.test(build) &&
    (listed ? listed.includes(build) : Number(build)>=Number(minimum))
  const identity={teamIdentifier:APPLE_TEAM_ID,bundleIdentifier:APPLE_BUNDLE_ID}
  // Apple validation categories: 2 = TestFlight, 4 = App Store.
  const allowedCategories=[2,4]
  const extensions={allowedValidationCategories:allowedCategories,required:true,...(listed?{allowedBundleVersions:listed}:{})}
  function verify({keyId,challenge,payload,attestation,assertion},registration) {
    try {
      let {publicKey,signCount=0,build}=registration??{}
      if(!registration){
        if(!attestation)reject()
        // Check validity windows in addition to the verifier's pinned Apple
        // root, chain signatures, nonce, app ID, environment and credential ID.
        const chain=cbor(attestation)?.attStmt?.x5c
        if(!Array.isArray(chain)||chain.length!==2)reject()
        const now=Date.now()
        for(const der of chain){
          if(!(der instanceof Uint8Array))reject()
          const cert=new X509Certificate(der)
          if(!(cert.validFromDate.getTime()<=now && now<cert.validToDate.getTime()))reject()
        }
        const result=verifyAttestation({...identity,attestation,challenge,keyId,
          allowDevelopmentEnvironment:false,authenticatorExtensions:extensions})
        if(result.environment!=='production'||!allowedCategories.includes(result.validationCategory) || result.keyId!==keyId)reject()
        publicKey=result.publicKey
        build=result.bundleVersion
      } else if(attestation)reject()
      const data=cbor(assertion)?.authenticatorData
      if(!(data instanceof Uint8Array)||data.length<37)reject()
      const result=verifyAssertion({...identity,assertion,payload,publicKey,signCount})
      // Older assertions contain just RP ID, flags and counter. If the OS
      // adds signed distribution metadata, validate it on this request too.
      if(data.length>37){
        const metadata=cbor(data.subarray(37))
        const category=metadata?.apple_validation_category_01
        const version=metadata?.apple_bundle_version_01
        if(!(category instanceof Uint8Array) || category.length!==4 ||
           !allowedCategories.includes(Buffer.from(category).readUInt32LE()) || !allowed(version))reject()
        // An update can keep its App Attest key. Advance the stored build
        // only on verified signed metadata, preserving the original budget.
        build=version
      }
      if(!allowed(build))reject()
      return {publicKey,build,signCount:result.signCount,register:!registration}
    } catch { reject() }
  }
  // Release probes use the same validated allowlist. The build in a query
  // is never used for authorization, which still requires Apple's proof.
  verify.allowsBuild = allowed
  return verify
}
