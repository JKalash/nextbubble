# Website beta: self-service enrollment

The landing site is https://nextbubble.app, hosted by Cloudflare Pages project `nextbubble` in account `3474ad30b6f6e5789cb3daed27a2e75e`. It is currently a direct-upload site, without a Git connection. The checked-in source is `showcase/`.

The owner requires all testers to use the owner's server-side OpenAI key. Never publish a personal/BYOK build to the website cohort. Build 289 is personal/BYOK and is not suitable.

## Enrollment

Use a capped Apple TestFlight public link. Apple handles enrollment, installation, updates, and feedback. No emailed requests, manual tester approval, separate mailing service, or database of website emails is needed. A public link is shareable, so the app still authenticates users with Apple and enforces service allowances.

The **Website Beta** external group has been created:

- App: `6846670555` / `com.jkalash.nextbubble`
- Group: `7cca4c06-6651-45c8-aae4-1b82b767cd8c`
- [Manage group](https://appstoreconnect.apple.com/apps/6846670555/testflight/groups/7cca4c06-6651-45c8-aae4-1b82b767cd8c)

The public link is configured for 20 testers on supported iPhones. Apple declines new testers while the group has no compatible build. Add the validated hosted build, complete Beta App Review and test the public link from Manage group on an eligible iPhone. Run `python3 scripts/website-beta.py "$TESTFLIGHT_LINK"` and deploy `build/website-beta.zip` to Cloudflare. Explain that TestFlight is needed and the pilot includes limited AI access with no OpenAI setup. Do not invent a link or enable enrollment before there is an approved hosted build.

Future approved hosted builds go into this same group with automatic tester notifications. Existing testers get updates without reapplying. Review build expiry and operational alerts as part of releases. Apple review remains a platform requirement.

## Hosted build

The app and keyboard use `hosted.yml` and the existing signed-in service. The secret OpenAI key never appears in the IPA or website. Each account automatically receives the limits in `Service/free-allowance.json`; no operator grant is needed for the public/global service. Purchases remain disabled.

```sh
bundle exec fastlane ios hosted_archive \
  build_number:BUILD_NUMBER revision:FULL_COMMITTED_SHA \
  service_host:nextbubble-api.onrender.com privacy_url:https://nextbubble.app/privacy.html
bundle exec fastlane ios hosted_upload build_number:BUILD_NUMBER
```

The hostname and privacy URL above are intended addresses, not proof they are deployed. Use them only after configuration and live checks. Archive exports an App Store IPA and runs the signed hosted bundle gate, which rejects personal OpenAI code, mismatched identities and unconfigured endpoints. `verified.json` is written only after that gate succeeds; upload checks the IPA digest. An App Store Connect API key JSON can be supplied through `ASC_API_KEY_PATH`, or Fastlane's existing Apple login can be used. The Apple API key is distinct from the OpenAI key and Sign in with Apple key.

The archive uses an exact committed source snapshot, so other contributors' uncommitted changes are not included or modified. `hosted_upload` uploads only; it does not automatically expose an unreviewed build to website visitors.

## Current state

- While enrollment is closed, the beta buttons lead to a status message and the gallery. No email invitation requests. After approval, package the verified group link to route all three beta buttons directly to Apple. This switch requires a new Pages upload. Package the pending state with `python3 scripts/website-beta.py --pending` and upload `build/website-pending.zip`.
- Hosted build 295 from d9cacb9 uploaded through Xcode on 17 December 2026. The privacy and help page is live at https://nextbubble.app/privacy.html. Verify live sign-in on an iPhone before opening the Website Beta group.
- Render serves https://nextbubble-api.onrender.com using Neon PostgreSQL. The service is active. Health, readiness, challenge issuance and rejection of an empty login passed. Both models separately returned success to synthetic requests. These checks do not establish end-to-end Apple login or keyboard functionality.
- The Render service and Neon project are on free plans. No paid resources have been created.
- Public beta deployment preparation is in `Deployment/public-beta.md`.

References: [Apple external testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/), [Cloudflare direct upload](https://developers.cloudflare.com/pages/get-started/direct-upload/).
