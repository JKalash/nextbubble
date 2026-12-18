# Fastlane

Start with [Shipping NextBubble](../docs/shipping.md) for the combined workflow. The lower-level commands below remain available. See [website beta enrollment](../docs/website-beta.md) for the hosted archive and upload lanes. Keep personal builds out of TestFlight.

Use Ruby 3.3 or newer and Bundler, following the [Fastlane setup guide](https://docs.fastlane.tools/getting-started/ios/setup/). On macOS:

```sh
brew install ruby
export PATH="$(brew --prefix ruby)/bin:$PATH"
bundle config set --local path vendor/bundle
bundle install
bundle exec fastlane lanes
```

Run all commands from the repository root. Add the Ruby PATH setting to your shell profile if needed. Commit `Gemfile.lock` when updating dependencies with `bundle update fastlane`.

```sh
bundle exec fastlane ios checks
bundle exec fastlane ios build
bundle exec fastlane ios archive build_number:278
```

`checks` runs the standalone Swift suites; `build` compiles the app and its extensions for the simulator without signing. Build output goes in `build/fastlane/`.

The `archive` lane prepares a local internal-only hosted pilot export. It requires the [reviewed deployment settings](../docs/testflight.md). It never uploads. Use the separate [RevenueCat QA export](../docs/revenuecat-sandbox.md) for purchase testing. Personal development builds stay on the owner’s devices.

## External free TestFlight preview

Follow the [external beta instructions](../docs/testflight.md#external-free-beta). After practice approval, `bundle exec fastlane ios external_beta build_number:305 sponsored_practice:true` signs a local public beta. Confirm the number first. The example uses 305.

With separate upload approval, `bundle exec fastlane ios hosted_upload build_number:305` runs the same guarded upload as `python3 scripts/ship.py upload beta 305`. It verifies the signed TestFlight export, exact CI revision, service compatibility and approved build list. The legacy `hosted_archive` lane stores offline exports in `build/HostedTestFlight` for inspection only. Use a fresh number for the public beta.

## Internal purchase QA

After signing approval, use a clean checkout of the reviewed commit. Set these environment variables for the [isolated RevenueCat sandbox](../docs/revenuecat-sandbox.md#local-internal-export-after-signing-approval).

- `DEVELOPMENT_TEAM` and `NEXTBUBBLE_SOURCE_REVISION` identify the Apple team and full reviewed HEAD SHA.
- `NEXTBUBBLE_SERVICE_HOST` must point to the purchase QA service. Set `NEXTBUBBLE_PRIVACY_URL` to the reviewed HTTPS notice.
- `NEXTBUBBLE_RC_PUBLIC_KEY` must be the Apple app’s public SDK key. Keep server secrets out of the build.

Sponsored practice defaults to off. Leave `NEXTBUBBLE_PRACTICE_HOST` unset. After separate approval, set `NEXTBUBBLE_SPONSORED_PRACTICE=YES` together with `NEXTBUBBLE_PRACTICE_HOST` for the distinct EU practice service.

The wrapper also accepts these public settings in ignored `Config/PurchaseQA.local.xcconfig`, one NAME=value per line without spaces or quotes. Environment values take precedence. Always provide the revision through the environment and check the number is unused in App Store Connect.

```sh
NEXTBUBBLE_SOURCE_REVISION="$(git rev-parse HEAD)" bundle exec fastlane ios purchase_qa build_number:296
```

This lane passes `--trial-first` and fixes the Apple products to `com.jkalash.nextbubble.pro.monthly` and `com.jkalash.nextbubble.pro.yearly`. It exports and verifies a local internal-only IPA under `build/PurchaseQA/296/`. It never uploads, changes store offers or enables live sales.
