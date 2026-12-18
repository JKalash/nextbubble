# OpenAI practice

Maya opens with a local line. Online practice shares the chat only on the first send, labelled **Send to OpenAI**. The separate practice studio uses **Start with OpenAI**. The personal development build uses its configured Keychain credential. The hosted app never contains an OpenAI key. A signed-in, consenting user can spend one reply per request when the app offers account practice. The app discloses that route before starting. The five guided lessons and writing both sides of a practice chat work offline without a model.

The exercise lasts three outgoing messages. It can ask for a partner line, translation, polish, three ideas or a comparison. The regional provider receives the fictional scene, practice messages, requested draft and session style hints. It receives no attestation envelope, account identifier, automatic edit archive or saved conversations. No choice or final rewrite is needed to continue. Only an explicit save can keep practice learning. A preference can reinforce a pattern in the writer’s own examples. It cannot add AI wording to the profile. If the two versions have identical wording, show it once and offer an optional rewrite. There is no vote. With explicit opt-in, a distinct eligible rewrite can be saved as one local correction. The review sends no additional AI request.

Practice translation and Polish reject a narrow, known English-to-Arabizi error where the first ability clause changes speaker. The service checks this before delivery, so an unusable answer returns the signed-in reply allowance. The provider attempt still counts against the global budget and, when sponsored, the installation cap. This check is specific to practice. It does not certify meaning or change keyboard translation.

## Sponsored introduction

This route is **off by default**. The private EU configuration and the external beta have different gates. Both require production App Attest, explicitly allowed builds and an installation, source, practice and global budget.

### Check the service before uploading

Request `GET /v1/capabilities?build=305` with the candidate’s numeric build number on each intended host. The request needs no account, token or chat content. Require HTTP 200 and numeric `voiceStudy: 1` on the signed-in service. For sponsored practice require `sponsoredPractice: true` on the practice host for that exact build. A disabled verifier or a build outside its approved list returns `false`. A malformed build query returns HTTP 400.

This checks the deployed request format and configured build list. The release still needs a successful real-device introduction to verify App Attest, provider access and available budget. A healthy `/ready` alone only verifies database readiness.

### External TestFlight beta

Only the free global service for `com.jkalash.nextbubble` accepts `NB_BETA_PRACTICE=1`. Set `PRACTICE_BUILDS` to a minimum such as `305+`, so every later TestFlight build works without another change, or to an approved numeric build list and `MAX_DAILY_PRACTICE` to a positive request cap within `MAX_DAILY_REQUESTS`. Reverting requires removing the opt-in flag and setting the cap to zero. Proxy addresses may share the same source budget. Check this on the actual deployment before broadening access.

Build with `python3 scripts/ship.py build beta <number> --sponsored-practice`. Check the signed archive, privacy notice and installation proof before inviting anyone. The same flag on `submit` is required for an upload and retries. Standard beta builds still default to offline introductions. Purchase QA uses its own path.

The first send shows how OpenAI uses the chat for replies and a first Bubbleprint. The notice disappears after sending. A filtered draft stays in the field for editing or **Send offline**, which keeps the rest of that conversation local. The final sketch uses only three filtered, distinct outgoing lines, one extra sponsored request. No stored history or profile accompanies it. If the result lacks a supported observation, the app keeps the offline recap. The keyboard only uses deeper patterns after an explicit opt-in. See [Bubbleprint](../docs/bubbleprint.md).

### Private EU rehearsal

The first stopped change set must keep `DailyPractice=0` and `PracticeBuilds=off`. See [the deployment checklist](../Deployment/README.md). Never use a simulator, synthetic proof or the personal build as evidence of distribution attestation.

1. Apply `Service/schema.sql`, then `Deployment/runtime.sql` as owner before updating the service. This includes the new tables even while sponsorship is off. Confirm the private network, approved EU OpenAI project, spend cap, staff access and data disclosures. Keep sales disabled.
2. Use the same Apple team and bundle identifier on the service and app. Enable App Attest for the hosted app. Check a signed Release export with `NEXTBUBBLE_SPONSORED_PRACTICE=YES`, a reviewed numeric build and production App Attest entitlement. Confirm the keyboard and share extension have no attestation permission. Check the actual provisioning profile.
3. Only in a separately approved private pilot, set `PracticeBuilds` to a comma-separated list of up to ten reviewed TestFlight builds and set a positive `DailyPractice` no greater than `DailyRequests`. They supply `PRACTICE_BUILDS` and `MAX_DAILY_PRACTICE`. Do not roll out the app flag to testers until the service is ready. Test through the private ingress with a real phone and fictional messages.
4. To stop new sponsorship, set the daily practice cap to zero, drain old tasks and confirm both routes return 404 on every replica. An app still offering the exercise should keep the draft and continue offline. It must never silently charge a signed-in allowance.

## Verification and spending

The implementation follows [Apple’s validation guide](https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server). The app requests a two-minute, single-use challenge using the installation key ID. The initial request includes an attestation of the challenge. Every request includes an assertion over the exact bytes of `NextBubble.practice.v1`, a newline, the challenge, another newline and the UTF-8 practice payload. The service consumes the challenge for that key. It checks the Apple chain, nonce, app identity, production environment, key, TestFlight category 2 and approved build on registration. An assertion must verify with the registered public key and advance the counter.

A signed assertion carrying Apple distribution metadata must name an approved TestFlight build. It can advance the registered build across an update while retaining the same key and budget. An assertion without metadata relies on the last verified registration. Removing that build from the list can therefore block returning users. Include overlapping builds during a planned update. Do not equate this with proof of the current installed version on every request. Test upgrades and retirement on real hardware. Never accept an unsigned client build number or an installation UUID as a fallback.

- Per network source, the private ingress permits 18 new challenges per UTC minute across replicas. A process also caps total practice traffic from one source at 36 requests per minute.
- The writer commits the signed counter with the four budgets before invoking the provider. Limits are 12 attempts per key in a 30-day window, 120 per source per UTC day, the daily intro cap and the daily global cap. Accepted attempts include failed generations. Malformed or replayed proofs cannot spend an attempt. A key is specific to an installation. Reinstalling can create a new key, so the global limits remain essential.
- PostgreSQL keeps challenge digests with keyed installation tags in an unlogged table. It retains a public key, signed counter, verified build and keyed tag until 30 days of inactivity. Per-key spend rows expire after 30 days. Daily source and total rows expire after two days. Cleanup runs on startup and every ten minutes. Backups have their own retention. Practice records have no account reference or message text.
- The client persists the Apple key identifier in Keychain by host. It retries an Apple service outage once on the same challenge. A device invalid-key error can replace a key at most once per day. HTTP errors never trigger key rotation or automatic replay of a metered POST.

## Pilot acceptance

Check fresh registration, re-entry after relaunch, a device update retaining the key, retired builds, network loss before and after the provider request, exhausted limits, account changes and unsupported hardware. Confirm the free flow does not change the account allowance. Inspect [aggregate timing and admission counts](../Evaluation/README.md#find-slow-operations-in-the-private-pilot) without recording a message or key. Simulator tests use a fixture for Apple. Local service tests use real P-256 signatures and seeded registration, so a first successful Apple-signed production registration is still a release gate.

The private pilot normally uses its own service for practice. For [internal purchase QA](../docs/revenuecat-sandbox.md#optional-private-practice-rehearsal) the app must instead have a distinct signed NBPracticeHost pointing here. Keep sponsorship disabled on the billing service. Approve the client build and limits separately on this private EU service.
