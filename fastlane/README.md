# Fastlane

For the owner-funded website beta, use the [hosted archive/upload lanes](../docs/website-beta.md). The personal lanes below require each tester's own OpenAI key and must not be used for website enrollment.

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
bundle exec fastlane ios upload build_number:278
```

`checks` runs the standalone Swift suites; `build` compiles the app and its extensions for the simulator without signing. Build output goes in `build/fastlane/`.

`archive` and `upload` reuse `scripts/testflight.sh` and its existing Apple team, bundle identifiers and export configuration. Sign in to Xcode with the configured developer account first. Choose an unused build number greater than the last uploaded build; 278 above is only an example. Archive requires a clean working tree so the embedded source revision identifies the build. Commit intended changes and move unrelated untracked files outside the checkout before archiving.

Archives stay in `build/TestFlight/<number>/`. Archive only builds locally. Upload explicitly sends that existing archive to App Store Connect, without assigning testers or submitting an App Store release. See the [TestFlight guide](../docs/testflight.md) for account details and post-upload steps.

These distribution lanes are for the personal/BYOK app. Hosted and purchase QA builds retain their separate release workflows and validation described in the project documentation.
