# Contributing to NextBubble

Open the checked-in Xcode project on macOS. The [setup guide](README.md#set-up-the-development-build) covers signing for a device. Keep team IDs and provisioning changes local.

| Directory | Responsibility |
| --- | --- |
| App | Setup, practice chat, conversation review and settings |
| Keyboard | Typing, suggestion controls and insertion |
| CaptureShare | Screenshot share extension |
| Shared | OCR, context selection, Keychain storage and model requests |
| Tests | Standalone Swift checks with simulated HTTP responses |

Run `./scripts/check.sh` before submitting changes. Build the NextBubble scheme too. When adding files, update target membership in both the project and `project.yml`.

For keyboard changes, test ordinary typing without Full Access and confirm that tap-only mode waits for a request. For capture changes, try correcting a speaker and discarding a screenshot. Use invented content throughout.

Describe what changed and how you tested it. Review `git diff --cached` for personal data. Report sensitive bugs [privately](SECURITY.md).

## Screenshot gallery

Open `showcase/screens.html` locally. Run `python3 scripts/gallery.py` to check the catalog and its images. Refreshes automatically list new named test captures under **New screens**. Move their entries in `showcase/screens.js` into a topic and refine captions when updating the repository snapshot. Use only synthetic fixtures.

Run `bash scripts/refresh-gallery.sh` with Xcode, an iPhone simulator, XcodeGen and WebP (`brew install xcodegen webp`). It creates disposable devices. The installed keyboard and share checks require iPhone 18 Pro Max on iOS 27.2. Other runtimes retain the eight reviewed extension images. Settings, Voice, PerPerson and VoiceEditPreference come from the companion tests. Use only a disposable simulator for the fictional profiles. Screens without a current test keep their reviewed images.

The Screenshot gallery workflow serves `showcase/screens.html` at both the GitHub Pages root and `screens.html` to preserve existing screenshot links. The product site at https://nextbubble.app/ is published separately and owns TestFlight enrollment. Changes to the site or gallery scripts on main deploy the checked-in snapshot. Monday at 06:17 UTC and manual runs with refresh enabled recapture the UI first. If a companion or keyboard test fails, Actions warns and uses only captures from passing tests. Missing screens retain the reviewed snapshot. Less than half the expected coverage in either suite blocks publication. Refreshes update GitHub Pages only, without writing to the branch. Review and commit local captures to update the repository snapshot.

See [test results, nightly integration and coverage](docs/testing.md) for the CI schedule, local commands and device checks.
