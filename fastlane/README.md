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
```

`checks` runs the standalone Swift suites; `build` compiles the app and its extensions for the simulator without signing. Build output goes in `build/fastlane/`.

The `archive` lane prepares a local internal-only hosted pilot export. It requires the [reviewed deployment settings](../docs/testflight.md). It never uploads. Use the separate [RevenueCat QA export](../docs/revenuecat-sandbox.md) for purchase testing. Personal development builds stay on the owner’s devices.
