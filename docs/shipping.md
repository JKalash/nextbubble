# Shipping NextBubble

Run from the main checkout on a Mac. Start with `python3 scripts/ship.py plan`. This reads the marketing version, source commit, local export directories and local tags. Use a single increasing build sequence across both channels. Check [App Store Connect](https://appstoreconnect.apple.com/apps/6846670555/testflight) for numbers used on another machine. The suggestion reserves nothing.

| Channel | App | Render branch | Apple distribution |
| --- | --- | --- | --- |
| `beta` | Hosted free preview | `main` | Eligible for external TestFlight review |
| `qa` | Trial-first RevenueCat sandbox | `main` | Internal only |

Both use the same Apple record. Live sales remain disabled. The personal development project is outside this flow.

## Short path

After installing the prerequisites below, confirm an unused build number in Apple. The examples use 305. For a public beta, first approve the [practice budget and build list](../Service/practice.md#external-testflight-beta) and deploy a compatible service. Check the exact build before signing.

```sh
python3 scripts/ship.py probe-beta 305
```

This checks database readiness, sign-in challenge issuance, assistant authentication, Bubbleprint protocol v1 and sponsored Maya for that build. Omitting the number runs only the hourly availability checks. Neither probe contacts OpenAI. A real TestFlight device must still prove App Attest, provider access and a successful Bubbleprint through sign-in before external distribution.

With approval to sign and upload, run `python3 scripts/ship.py submit beta 305 --sponsored-practice`. The beta API deploys itself on Render once CI passes on `main` and must stay compatible with every build still on TestFlight. If the live API still runs older `Service/` or `render.yaml` code than this commit, the upload stops until that automatic deploy is live. It then checks CI and service compatibility, signs and verifies a clean commit, rechecks the service and uploads with Fastlane. It leaves distribution and review untouched. A retry verifies an existing export against HEAD and refuses a recorded duplicate upload. Check Apple first if an upload was interrupted. For purchase QA use `submit qa` with its own number and no practice flag.

After Apple reports that the exact build processed, run `python3 scripts/ship.py finish beta 305 --processed`. This pushes the annotated tag and prepares a private GitHub prerelease draft with the source and IPA checksum. Rerunning checks the remote tag and skips an existing release. Substitute `qa` for internal testing, which creates only a tag. Neither command publishes a release.

For an API, use `python3 scripts/deploy.py promote qa` or `python3 scripts/deploy.py promote beta`. Review the diff and type the displayed service name to proceed. The script rechecks the exact candidate and live revisions before triggering Render. To register a deployment that already exists, `python3 scripts/deploy.py record qa` or `record beta` confirms readiness and writes a GitHub history entry without modifying Render.

## Prepare a build

Install Xcode, XcodeGen, GitHub CLI and the [locked Fastlane bundle](../fastlane/README.md). Sign in to the team in Xcode and run `gh auth status`. For QA keep the public Apple SDK key in ignored `Config/PurchaseQA.local.xcconfig` as `NEXTBUBBLE_RC_PUBLIC_KEY=appl_…`. The shortcut pins the two service hosts and the live privacy URL. An environment variable alone cannot enable sponsored practice. Use the separate [pilot procedure](testflight.md) for other configurations.

Only when changing the customer-facing version, run e.g. `python3 scripts/ship.py version 1.1`. This edits the shared project spec and Xcode project together. Check the diff and commit before building. Keep the same marketing version for ordinary beta iterations.

With signing approval, choose one channel and an unused number. The example uses 305.

```sh
python3 scripts/ship.py build beta 305 --sponsored-practice
```

This signs a clean Git snapshot, exports and inspects it locally. An offline export remains available for local inspection only. Public beta checks and uploads require the signed practice flag. Historical verification, tags and drafts remain available without live sponsorship. For internal purchase testing use `build qa` with its own number. Output lives under `build/TestFlight/<number>` or `build/PurchaseQA/<number>`. Never commit the output. If export fails, inspect the partial directory before choosing a fresh number.

## Check, upload and record

Each command stands alone. No command below pushes main. Get approval for external writes. Use the exact same channel and number throughout.

| Command | Effect |
| --- | --- |
| `python3 scripts/ship.py verify beta 305` | Offline recheck of the IPA, receipt, export settings, signatures, app and both extensions. |
| `python3 scripts/ship.py check beta 305` | Also require signed live practice, green CI for the exact SHA on main and the numbered beta service probe. |
| `python3 scripts/ship.py upload beta 305` | Repeat checks, then send the IPA to Apple through Fastlane Pilot. No submission or group assignment requested. |
| `python3 scripts/ship.py tag beta 305 --processed` | After confirming processing in Apple, create and push one annotated tag with the IPA digest on the verified SHA, even if HEAD moved. |
| `python3 scripts/ship.py draft beta 305` | Create a GitHub prerelease draft from the published tag. Review and edit the notes separately. No IPA attachment. |

Upload needs a Fastlane Apple login or an external JSON key file via `ASC_API_KEY_PATH`. Keep that file outside Git. `uploaded.json` records a successful upload command only. If interrupted, check Apple before retrying. Existing automatic tester groups can receive eligible builds according to Apple settings. Review those settings first. For external testing, use **Website Beta** only after the [device checks](onboarding-device-check.md) and appropriate review approval.

Tags follow `ios/v1.0-beta.305` or `ios/v1.0-qa.302`. An explicit tag push exposes the version, commit and digest to repository readers. Internal QA has no GitHub Release. Keep stable version tags for actual store releases. Normal branch pushes and PRs run [CI](https://github.com/JKalash/nextbubble/actions/workflows/checks.yml). Only superseded PR checks are cancelled. Build tags reuse the verified source run. Run the full simulator and load suites by manual dispatch for release candidates. These checks need no signing keys.

## Upload a release without a Mac

[Upload to App Store Connect](https://github.com/JKalash/nextbubble/actions/workflows/app-store.yml) runs `ship.py submit release` on a GitHub Mac. It accepts only main, needs green checks for that commit and never submits for review.

Create an `app-store` environment in the repository settings, limit it to the main branch, and add these secrets there:

- `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8` (the whole `.p8` file) from an App Store Connect team key with the Admin role. Apple needs that role to manage distribution signing.
- `NEXTBUBBLE_RC_PUBLIC_KEY`, the public Apple SDK key from RevenueCat.

Then [Submit to TestFlight and App Review](https://github.com/JKalash/nextbubble/actions/workflows/submit-review.yml) takes the version and build number. It waits for Apple to process the build, gives it to **Internal Testing**, creates the version with the text in [release-notes.json](release-notes.json) and submits it. It also adds the store languages in [store-listing.json](store-listing.json) that do not exist yet, and never replaces text already in App Store Connect. An approved version waits for a manual release. The public **Website Beta** group is a separate choice, because TestFlight purchases are free.

Revoke the key in App Store Connect if it is ever exposed. Each run can add a development certificate to the Apple team. Remove old ones if Apple reports the limit.

## Deploy an API independently

Use the Render CLI in the existing workspace. The GitHub identity needs deployment write access for apply. The plan reads the remote branch, service configuration, current deployment and CI. It checks the candidate is the exact pushed branch head and a descendant of the live commit. Review the diff, SQL compatibility, secrets and prior revision before applying. Auto-deploy stays off. A site change does not require an API deploy.

```sh
python3 scripts/deploy.py status beta
python3 scripts/deploy.py status qa
python3 scripts/deploy.py plan qa HEAD
```

For the beta API run `python3 scripts/deploy.py plan beta main` from the main checkout. Its root Docker image requires Service/render.mjs. The QA service builds from the Service directory on main.

After approval, copy the full candidate and live SHAs from the plan into the command below.

```sh
python3 scripts/deploy.py apply qa CANDIDATE_SHA --from LIVE_SHA
```

Apply checks the plan again, opens a [GitHub deployment](https://github.com/JKalash/nextbubble/deployments) with auto-merge disabled, and triggers only the pinned Render service and commit. Success requires that deploy ID to go live and its /ready endpoint to return 200. This is a readiness check. Test authentication, purchase reconciliation and keyboard requests separately.

If the command fails or loses connectivity, inspect the printed Render deployment and GitHub record before retrying. A reporting error can occur after traffic moved. Check `status` and the prior SHA. Rollback is a separate operator decision after confirming database compatibility. This tool cannot change database schemas, credentials, plans or DNS.

## Website

Open [Prepare or deploy website](https://github.com/JKalash/nextbubble/actions/workflows/website.yml) on main. Enter the full main commit SHA. Leave Publish unchecked for the ZIP alone. An empty link uses Website Beta. Select the hide option to remove the invitation from the website. Publish only after checking the exact enrollment state and setting the `nextbubble-website` environment secret `CLOUDFLARE_API_TOKEN` with Pages edit access and variable `CLOUDFLARE_ACCOUNT_ID`. Restrict this environment to main. The deployment compares the live homepage and privacy notice to the uploaded files. Inspect Cloudflare before retrying a verification failure.


Run `python3 scripts/deploy.py site main` to package the default [TestFlight invitation](https://testflight.apple.com/join/SfjNaedV). Use `--pending` to hide the website buttons or `--approved-link "$TESTFLIGHT_LINK"` to override the invitation. Hiding buttons leaves Apple's link active.

[All testers](https://appstoreconnect.apple.com/apps/6846670555/testflight/testers) shows sessions, crashes, devices and feedback. Manage the public link, tester limit and approved builds in [Website Beta](https://appstoreconnect.apple.com/apps/6846670555/testflight/groups/7cca4c06-6651-45c8-aae4-1b82b767cd8c).

Upload the reviewed ZIP to the NextBubble Cloudflare Pages project after publication approval. Verify the homepage, privacy page and enrollment on iPhone. Legacy GitHub Pages links redirect to nextbubble.app. The gallery workflow keeps refreshed simulator captures in its Actions artifact.

## Build history

[Current builds](../README.md#build-status) · [Tags](https://github.com/JKalash/nextbubble/tags) · [TestFlight in App Store Connect](https://appstoreconnect.apple.com/apps/6846670555/testflight/ios)

| Build | Source | Verification at backfill |
| --- | --- | --- |
| 1.0 (295) | [d9cacb9](https://github.com/JKalash/nextbubble/tree/d9cacb90db136e521bb2b7cbba104bb0ba5e295e) | Historical upload. Signed bundle and digest verified. [Service CI failed](https://github.com/JKalash/nextbubble/actions/runs/50127388639) because the image check did not expect render.mjs. No release tag. |
| 1.0 (297) | [e3d59f1](https://github.com/JKalash/nextbubble/tree/e3d59f1022059393d7ec40a32c278c45dcd14e41) | [External prerelease](https://github.com/JKalash/nextbubble/releases/tag/ios/v1.0-beta.297) · [CI](https://github.com/JKalash/nextbubble/actions/runs/50139683518) |
| 1.0 (300) | [c90998f](https://github.com/JKalash/nextbubble/tree/c90998f2e2b1bc2eb32dc21c9c82ce6020344ec0) | [Internal QA tag](https://github.com/JKalash/nextbubble/tree/ios/v1.0-qa.300) · [CI](https://github.com/JKalash/nextbubble/actions/runs/50178367102) |

[Refresh build status](https://github.com/JKalash/nextbubble/actions/workflows/build-status.yml) reads iOS tags, published releases and successful GitHub deployment records. It updates only the marked README table on main after tag creation, releases and API deployment success. It also runs daily or on demand to catch events on older commits. A change triggers full CI for the new README commit. Pull main before signing.

Beta and QA show the highest tagged build number in each channel. Production requires a published stable release tagged like `ios/v1.0.0`. These records identify source, not Apple approval or real-time uptime. For deployments outside the shipping script, use the record command above after checking readiness.
