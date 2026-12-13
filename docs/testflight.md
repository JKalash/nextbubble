# TestFlight

App Store Connect: [NextBubble](https://appstoreconnect.apple.com/teams/69a6de7a-6cf1-47e3-e053-5b8c7c11a4d1/apps/6846670555/testflight).

- Apple account: `joekalash@gmail.com`
- Developer team: Joseph Kalash (`43S54AHEMG`)
- App ID: `6846670555`; SKU: `nextbubble-ios`
- Bundle IDs: `com.jkalash.nextbubble`, `.keyboard`, and `.capture`
- Internal group: **Internal Testing**, with manual build assignment

The historical upload described below is the personal/BYOK app from `NextBubble.xcodeproj`. Live AI requires the tester's own OpenAI API key; the offline tour does not. It does not deploy or configure the hosted service. Its bundle IDs and shared Keychain group are separate from the existing personal device build, so that build's saved content and API key do not carry over.

## Hosted upgrade rehearsal

Launch uses the existing record above. A hosted TestFlight update would replace the personal TestFlight app on that device. Both builds can access the same shared Keychain group. The separately installed personal development app has a different identity.

1. Use a dedicated test device, a disposable account and fictional content. Review the signed app, keyboard and capture identifiers, shared Keychain group, Sign in with Apple, App Attest, service host and [sandbox configuration](revenuecat-sandbox.md#app-identity). Require explicit approval for upload and manual assignment to the test group. Keep the free pilot independent.
2. Seed a personal TestFlight build with a fictional key, sample wording and saved chat. Update in place. Check that the signed-out app and a new hosted account have no earlier conversations, automatic processing or personal key fallback. Verify that live assistance requires fresh consent.
3. In Account, cancel **Erase earlier data** and check that it remains available. Erase explicitly on the test device. Relaunch and verify the hosted profile still works, earlier data is gone and the extensions observe the same settings. Returning to a personal build cannot recover erased records.
4. Exercise Apple sandbox purchase, restore, renewal, expiry, refund and account switching before a wider test. Record the signed build, revision and results. Simulator tests and Test Store entries cannot replace this rehearsal.

## Personal build uploads only

The following script builds the personal app. Never use it to distribute the hosted app or purchase sandbox.

Sign in to Xcode with the account above. Commit the intended changes, choose a new build number greater than the last uploaded build, and run:

```sh
bash scripts/testflight.sh archive 277
bash scripts/testflight.sh upload 277
```

The first command archives locally; the second signs for distribution and uploads to Apple. Neither submits a public App Store release. Build numbers are preserved during upload. Archives are kept under the ignored `build/TestFlight/<number>/` directory.

After Apple finishes processing, resolve any export-compliance questions in TestFlight, add the build to **Internal Testing**, and verify the tester can install it. External testers require a separate group and may require beta review.

The initial 1.0 (276) archive is at `build/TestFlight/NextBubble.xcarchive`; its upload settings are also saved at `build/TestFlight/ExportOptions.plist`. Apple accepted the upload on 13 December 2026. Its encryption declaration was completed and the build was assigned to **Internal Testing**. App Store Connect confirmed one tester, one build, and `joekalash@gmail.com` as **Invited**.

For build 276, the encryption questionnaire selection was **None of the algorithms mentioned above**: the app uses Apple's Keychain and URLSession HTTPS, and CryptoKit only for SHA-256 digests. It does not implement its own encryption or link a third-party crypto library. Reassess this for future code changes; see [Apple's encryption documentation requirements](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/).
