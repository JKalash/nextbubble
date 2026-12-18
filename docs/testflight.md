# TestFlight

Start with [Shipping NextBubble](../docs/shipping.md) for the combined workflow. The lower-level commands below remain available.

App Store Connect: [NextBubble](https://appstoreconnect.apple.com/teams/69a6de7a-6cf1-47e3-e053-5b8c7c11a4d1/apps/6846670555/testflight).

- Apple account: `joekalash@gmail.com`
- Developer team: Joseph Kalash (`43S54AHEMG`)
- App ID: `6846670555`; SKU: `nextbubble-ios`
- Bundle IDs: `com.jkalash.nextbubble`, `.keyboard`, and `.capture`
- Internal group: **Internal Testing**, with manual build assignment

Every new beta and paid release uses the hosted service. The operator funds model calls. No tester should need a provider key, provider account or separate credits. Previous personal TestFlight builds used a different configuration. Do not assign those builds to testers.

## Service separation

Before signing, check the selected channel and service together. The archive helper and signed inspector both reject a purchase build on `nextbubble-api.onrender.com` and a free build on `nextbubble-purchase-qa.onrender.com`. The external beta needs [approved sponsored practice](../Service/practice.md#external-testflight-beta) on its own host. Purchase QA uses a separate approved host for any sponsored practice. These checks cover known endpoint mix-ups only. Verify the actual service revision and policy independently.

If a local purchase export fails this check, inspect the service host inherited by the shell. Exported values take precedence over `Config/PurchaseQA.local.xcconfig`. Unset a stale `NEXTBUBBLE_SERVICE_HOST` before running the purchase lane.

## Shared storage and signing

The hosted app, keyboard and share extension each need `group.com.jkalash.nextbubble` in the App ID assignment, provisioning profile, signed entitlements and `NextBubbleAppGroup` plist entry. The personal development project uses its own team and `group.com.jkalash.smarttranslate`. Keep the two containers separate. The Keychain access groups are unchanged.

The 18 December development builds passed all six checks. The old Store profiles predate the change. Use Xcode automatic signing with provisioning updates at the next local export. The signed inspector requires the group on all three components from build 301 onwards. Archive creation and a development signature alone do not verify App Store signing.

## Hosted upgrade rehearsal

Launch uses the existing record above. A hosted TestFlight update would replace the personal TestFlight app on that device. Both builds can access the same shared Keychain group. The separately installed personal development app has a different identity.

1. Use a dedicated test device, a disposable account and fictional content. Review the signed app, keyboard and capture identifiers, shared Keychain group, Sign in with Apple, App Attest, service host and [sandbox configuration](revenuecat-sandbox.md#app-identity). Require explicit approval for upload and manual assignment to the test group. Keep the free pilot independent.
2. Seed a personal TestFlight build with a fictional key, sample wording and saved chat. Update in place. Check that the signed-out app and a new hosted account have no earlier conversations, automatic processing or personal key fallback. Verify that live assistance requires fresh consent.
3. In Account, cancel **Erase earlier data** and check that it remains available. Erase explicitly on the test device. Relaunch and verify the hosted profile still works, earlier data is gone and the extensions observe the same settings. Returning to a personal build cannot recover erased records.
4. Exercise Apple sandbox purchase, restore, renewal, expiry, refund and account switching before a wider test. Record the signed build, revision and results. Simulator tests and Test Store entries cannot replace this rehearsal.

## External free beta

Confirm a fresh build number in App Store Connect and get approval for the [practice budget and build list](../Service/practice.md#external-testflight-beta). The example uses 305. Verify the service first, then sign the local export from the reviewed clean HEAD.

```sh
python3 scripts/ship.py probe-beta 305
bundle exec fastlane ios external_beta build_number:305 sponsored_practice:true
python3 scripts/ship.py check beta 305
```

This lane pins `nextbubble-api.onrender.com` and `https://nextbubble.app/privacy`. It ignores purchase QA environment settings. The free preview excludes the purchase SDK. Review `build/TestFlight/305/verified.json` against the intended revision, channel `external-beta`, `sponsored_practice: true`, host and SHA-256 of the referenced IPA before requesting upload approval. The export does not upload, assign testers or replace a build in review. The separate `purchase_qa` lane produces an internal-only artifact under `build/PurchaseQA`.

For a second inspection of an unpacked external build, pass `--external-beta --sponsored-practice` to `scripts/check-release.py` alongside the signed distribution arguments. Without this flag the signed inspector expects an internal free pilot. It checks for the external preview’s account entry and free exit in the companion executable and rejects them in either extension. These checks cover packaging. Use the [phone walkthrough](onboarding-device-check.md#external-beta-297-and-later) to verify presentation and dismissal.

## Internal hosted export

Use the approved Apple team and the private service’s hostname and public privacy notice. Set `DEVELOPMENT_TEAM`, `NEXTBUBBLE_SERVICE_HOST`, `NEXTBUBBLE_PRIVACY_URL` and `NEXTBUBBLE_SOURCE_REVISION` (the reviewed full HEAD revision). Run `bash scripts/testflight.sh archive <unused-build-number>` for a local signed internal-only export. This does not enable purchases or pre-login sponsored practice. That practice requires its own approved budget, App Attest configuration and an explicit `--sponsored-practice` on the free pilot exporter.

The export uses a clean Git snapshot, excludes local keys and checks the signed app and extensions. The model key belongs only in the service secret store. For purchase tests follow the [RevenueCat sandbox guide](revenuecat-sandbox.md). Get approval before distributing any build.

## Historical uploads

The initial 1.0 (276) archive is at `build/TestFlight/NextBubble.xcarchive`; its upload settings are also saved at `build/TestFlight/ExportOptions.plist`. Apple accepted the upload on 13 December 2026. Its encryption declaration was completed and the build was assigned to **Internal Testing**. App Store Connect confirmed one tester, one build, and `joekalash@gmail.com` as **Invited**.

For build 276, the encryption questionnaire selection was **None of the algorithms mentioned above**: the app uses Apple's Keychain and URLSession HTTPS, and CryptoKit only for SHA-256 digests. It does not implement its own encryption or link a third-party crypto library. Reassess this for future code changes; see [Apple's encryption documentation requirements](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/).

### Encryption declaration for future uploads

Builds 297 and 300 lacked the main app declaration. Answering Apple for an existing upload applies to that build. Future builds inherit the Boolean `ITSAppUsesNonExemptEncryption = false` from `Config/App.plist`. Both hosted CI configurations check the processed plist. The shipping script and Fastlane check the exported IPA before upload.

Bubbleprint uses Apple CryptoKit for AES-GCM link encryption and HMAC-SHA256 backup authentication. The [Apple encryption documentation table](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) distinguishes encryption supplied by the operating system from independent implementations. The iOS app also uses Apple networking, Keychain, hashing and RevenueCat signature verification through Apple APIs. Reassess the app, extensions and SDKs when adding cryptography or changing dependencies. If the assessment changes, update the declaration and release checks together following [Apple’s guidance](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption).
