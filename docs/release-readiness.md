# NextBubble release review · 12 December 2026

**Decision: ready for a private staging rehearsal once accounts are configured. Public distribution and charging remain blocked.** The private deployment is prepared locally. No AWS resources were created, no Apple products were published and no subscriptions are offered in this environment.

## What the product should do

Help someone understand an exchange and find a next message in their own voice. Each suggestion is a single editable message. A decision to leave the exchange alone is a valid outcome. The app never sends the message.

| Story | Implemented behavior | Evidence and remaining work |
| --- | --- | --- |
| First use | Try plans, Spanish and mixed signals offline. Choose automatic or tap-only. Practice before live access. | Simulator walkthrough passed. Complete setup on a fresh device with and without Full Access. |
| A copied invitation | Three choices prompted to leave the decision open, show conditional interest or decline. Swipe one at a time. | Simulated response checks. Grade all options on real hosted outputs, including no invented time or location. |
| Plans changed | Reason over up to 48 approved turns and 24,000 Unicode scalars, preserving an earlier correction when it fits. | An earlier decision survived 26 intervening lines in request construction. A long message can still exhaust the budget. |
| Ambiguous “yeah” | Offer to type just the previous question, share a screenshot or select history. | An isolated copy triggered zero requests. The keyboard fixture checked that the typed question came before the answer, with the right speakers and no changes to the draft. A new copy cannot interrupt an open review. |
| Screenshot | Share → NextBubble → Use in keyboard. Correct text, swap speakers or exclude lines above the keys. A correction drops any attached history, keeps the original ten-minute expiry and requires review on reopening. Only separately opted-in, clear screens in an empty field can start automatically. Back Tap stays manual. | 17 generated Apple Vision cases passed across light and dark themes, four sizes, two languages, clipped text, group headers, unknown speakers and a sensitive code. Third-party layouts and handoff still need real-device testing. |
| Trusted history | A title plus matching message sequence can suggest a saved chat. Choosing it is explicit. Inspect the exact messages behind a reply and any omitted count. A new copy clears identity. Confirmed context expires after five minutes, on field change or when the saved chat changes. A paste is temporary. Keep is separate for matching screenshot additions. | Synthetic overlap, omission, expiry, duplicate name, field switch and stale selection tests. Reconfirming a person sometimes costs an extra tap. |
| Draft and language | Default to a supported device language, infer the other language and stream meanings separately. Draft translation waits for an edit and explicit replacement. Undo restores the original. | English and Spanish are the initial test pair. French, German, Italian and Portuguese also have detection. Check real translations in both directions. |
| No contact | Exact English and Spanish stop requests produce a local recommendation to stop, with no draft, network request or usage charge. | Tested positive phrases, quoted speech, negations and temporary limits. Indirect or ambiguous requests still depend on model interpretation. |
| Unclear intentions | Request guidance for an approved exchange or provide one private direction in the expanded panel. Results and instructions expire with context. | Retry and context reuse tested. Have humans grade boundaries, uncertainty and appropriate nonresponse. |
| A private chat becomes a group request | In screenshot review, choose Draft a request for a group. No lines start selected. Only selected facts are sent, with no contact label or personal examples. Copy one draft locally for two minutes. | The simulated service checked the corrected shift, location and group request and rejected other context. Check names inside selected messages manually. Test real outputs for accuracy and discretion. |
| Mixed Lebanese Arabizi | Preserve Latin script, negations, times and familiar wording. A single term does not switch the language. Filtered copies are skipped. Explicitly pasting them opens a local preview requiring confirmation before sharing. | Heuristics only. Evaluate English and French code-switching with fluent users before making language claims. |
| Personal voice | Add examples or tap Remember on an edited insertion for a chosen person. Undo and forget are available. The hosted account screen can also erase saved chats, examples, the pending capture and diagnostics together. It turns off automatic suggestions and leaves the account in place. No cleared-field learning. | Pasted examples and per-chat examples are supported. A private development bank stays out of distributable bundles. No further training planned until held-out testing demonstrates a wording gap. |
| Typing | Familiar keys, popups, hold delete, caps lock and sliding accents. Slide from 123 for a single digit. Set up replies opens a Full Access guide while typing stays available. Common English and Spanish typos have conservative local corrections. Hold Space to change the preference. | Tests include Backspace undo and unmodified special fields. Physical typing quality, iPad and accessibility still need device review. |
| Live service | Sign in with Apple, then separately allow sharing. Chats, voice examples, automatic replies, screenshot handoffs and measurements belong to a specific device profile. Recreating a deleted account gets a fresh profile even on another phone. Bounded server operations, daily allowances, allowance refunds for provider failures including interrupted translations, explicit account deletion and revocation. | No live credentials in the repository. Hosted tests cover session expiry, context isolation after account changes, withdrawn consent, stale authorization errors, interrupted Apple verification, sign-out before the first result, cross-account purchase rejection and no developer-key fallback. |
| Paid access | A separately compiled app can show a StoreKit subscription, restore and manage it. The service verifies the transaction, account binding and current status. | The dormant StoreKit code passed a separate offline Swift type check. Purchase UI and listeners are compiled out of the pilot. The server rejects store credentials and ignores previously paid grants. Product creation, sandbox testing, final pricing and any sale require separate work and approval. |
| Diagnostics | Optional on-device counts of logical requests, replies, insertions, first edits and explicit dismissals. Off by default. Turning off removes the counts. | Average time begins at the request. A separate count shows how many successful automatic replies were ready within two seconds of observing a copy, including paste permission. Median and 95th percentile ranges appear after 20 results. No send inference. |

Older exploration of app-specific modes, automatic collection, whole chat imports, screen recording and translation-first settings is superseded. Preserve host-independent context, explicit choices and a working offline keyboard.

## Why the pilot uses one reasoning request

An earlier Mac comparison made 78 live requests with invented messages only. The estimated total at the rates used for that run was $0.136. Eight English scenarios per route yielded these medians for three complete suggestions.

| Configuration | Median | Slowest | Estimated USD per 1,000 sets at this input mix |
| --- | ---: | ---: | ---: |
| GPT-6 Luna, no reasoning | 1.38 s | 1.74 s | 0.130 |
| GPT-6 Luna, low | 2.17 s | 3.28 s | 0.179 |
| GPT-5.4 mini, low | 1.36 s | 3.16 s | 1.448 |
| GPT-6.1 Terra, low | 2.68 s | 3.23 s | 1.301 |
| GPT-5.4 plan, GPT-5.4 mini write | 7.43 s | 11.12 s | 9.235 |

Mini missed two short scheduling conflicts. Luna without reasoning dropped a building. The small test used one run per example and configuration. It did not evaluate a personal fine-tune or estimate population accuracy. The initial route uses Luna with low reasoning for replies, streaming Luna for translations and Terra only when guidance is requested. Recheck regional availability, pricing, speed and output quality in the actual pilot. Prioritize a held-out evaluation of wording before collecting training data. A smaller model should be judged on both logic and wording.

## Measured locally

| Check | Result |
| --- | --- |
| Swift checks | 256 Core, 49 Voice, 444 Typing and 33 Metrics checks passed. Private bank intentionally skipped. |
| Simulator | 19 keyboard checks from committed sources, 25 including concurrent work in the shared checkout, 23 in the hosted test application plus one iOS-to-service round trip. Two typing cases run in both configurations. All eight companion flows passed on two iPhone simulators. Four keyboard UI flows passed in isolation on an iPhone 17e simulator, with 18 screens captured. |
| App bundles | Both Release variants built for Simulator without signing. The hosted app and both extensions also passed an unsigned physical-device build. The hosted structural check passed with non-routable fixture addresses. Distribution validation rejected those unsigned bundles and their placeholder settings. The hosted release includes a universal conversation shortcut identifier. The personal build retains its original identifier for compatibility. |
| Service | 43 tests passed using synthetic identities, keys and model responses with a real disposable PostgreSQL database. The production entry point passed a verified TLS startup test with a restricted database role. A second startup with the wrong master key failed before listening. The same database also rejects changes to the environment, Apple team or bundle identifier. A missing session migration blocked startup. An Apple token endpoint outage blocked AI requests without decrementing allowances or destroying sessions. A mismatched signed identity invalidated sessions. |
| Load exercise | 10,000 synthetic accounts, one HTTP reply request each, 32 in flight. With session checks before delivery, three runs measured 1,881–2,286 requests/s at 27–31 ms p95. The combined run with the iOS service test measured 2,268 requests/s at 27 ms p95. An earlier version reached 2,833 requests/s at 24 ms p95. These runs did not control for other local workloads. Apple and model networking were substituted. These runs exclude internet latency, real inference, regional capacity, mobile networks and failover. |
| Paced load | 500 requests at 25/s with a fixed 2.2-second provider delay. The latest run had 0 errors, 56 in flight at peak, 2,206 ms median and 2,210 ms p95. A separate 80-request burst admitted 64 and returned capacity errors for 16. The next request succeeded. The private pilot deliberately limits concurrency to 12. |
| Evaluation | Five tests passed for the [22 synthetic stories and blind review](../Evaluation/README.md). Four passed for the [offline pilot calculator](../Evaluation/pilot.html). No new paid inference calls or human grades were collected. |
| Deployment | CloudFormation validated offline for eu-west-1. Six parameter checks, the four allowed ingress paths, eight aggregate alarm boundaries and five app archive tests passed. Eight locally altered templates with invalid networking, billing, region or database settings were rejected. Real signed entitlements are unverified. The local Docker daemon was stopped. The packaged image and CI run remain unverified. |

The [isolated recovery rehearsal](../Deployment/recovery.md) demonstrated that a pre-deletion dump revived all four synthetic sessions, a spent challenge and a stale aggregate count. A clean candidate rejected old sessions and kept the reconciled total. This procedure discards pilot identities. A second local rehearsal restored a physical backup plus later archived writes through an explicit cutover marker, with the original database stopped. 9,998 of 10,000 synthetic accounts correctly remained. A missing archive blocked promotion. Only a fresh simulated subscription verification restored access. Public launch still requires independently durable coverage of deletions and revocations during an unexpected outage, live Apple tests and a measured recovery on the actual infrastructure.

Passing a simulator UDID to the service suite starts a loopback-only server in the test harness. The real Swift client exercises challenge, synthetic sign-in, opt-in, streamed translation, replies, refinement, guidance, limits and account deletion against the actual API and PostgreSQL. The loopback service uses its own database so synthetic load cannot spend the iOS test allowance. Only the test copy uses HTTP on loopback. Real Apple and AI traffic is excluded.

The dedicated keyboard test host exercises a UIKit text field, private clipboard and simulated HTTP responses. The combined run includes concurrent paste-permission edits from another workstream. Commit `8e5bd2a` includes those clipboard implementation edits alongside the one-off reply direction. The UI tests cover real SwiftUI views with fictional content. The simulator covers a missing deployment, simulated login, consent across relaunch, allowance refresh, remote revocation, sign-out, deletion cancellation and confirmation. The first deletion attempt returned a simulated 503 after local data was erased. The app kept live replies off, showed the unfinished state and completed deletion on retry. The tests set and restore their own autocorrect preference so one test run cannot change the next. A simulated product ID did not expose a store. The group copy test used a private simulator pasteboard and confirmed removal of the shared capture. Test the actual Apple login and grant revocation on the private service.

The opt-in clipboard timer uses a monotonic clock. The simulator verified that a 550 ms synthetic paste delay reached the timing buckets. Only aggregate counts in fixed time ranges are saved for this metric. No clipboard timestamps are recorded. The interval ends when suggestions become available to the UI. It excludes time before detection, including opening the keyboard, plus the final screen draw. A separate device study must include those steps as well as timeouts, failures and user abandonment.

## Reproduce

Use Xcode and XcodeGen on macOS, Node 24, PostgreSQL 17 tools and OpenSSL 3. Set `DEVICE` to an isolated iPhone simulator UDID. These tests use no paid provider calls.

```sh
./scripts/check.sh
./scripts/check-screenshots.sh
python3 scripts/test-release.py
./scripts/check-keyboard.sh "$DEVICE"
./scripts/check-keyboard.sh "$DEVICE" hosted
bash scripts/check-companion.sh "$DEVICE"
bash scripts/check-keyboard-ui.sh "$DEVICE"
npm ci --prefix Service --ignore-scripts
node --test Evaluation/*.test.mjs
PACED=1 BENCH=1 bash Service/check.sh "$DEVICE"
bash Service/smoke.sh
bash Deployment/rehearse-recovery.sh
bash Deployment/rehearse-archive.sh
python3 -B Deployment/test_preflight.py
python3 Deployment/check-monitoring.py
cfn-lint -r eu-west-1 -t Deployment/eu-staging.yaml
```

The keyboard UI suite runs the extension surface in an isolated simulator app with a fake conversation and local responses. Its private pasteboard and text proxy avoid other apps. Set `SCREENSHOT_DIR` to an empty absolute path outside the repository to keep the walkthrough captures. Run only one UI suite at a time per simulator. Two overlapping runs interrupted one another during testing, so the script now takes a per-simulator lock. The screenshot test starts with recognized lines and does not exercise a live Share sheet or a third-party chat. It corrected a misread time from three to five, verified the resulting suggestion and inserted it on tap. Other flows exercised the missing question, bilingual replies and guidance, the Full Access guide and offline typing. The keyboard displays the Settings path. Only the companion has a button to open Settings directly.

The [Swift checks workflow](../.github/workflows/checks.yml) includes an optional manual run for the simulator suites. The corresponding suites ran locally. The workflow has not been dispatched remotely.

[Private EU deployment](../Deployment/README.md) covers the host, roles, secret fields, network, startup and rollback. [Apple configuration](../Service/Apple.md) covers actual credentials, staging and purchases. The checked-in NextBubble project remains the developer build. Generate the hosted project separately with `xcodegen generate --spec hosted.yml`.

## Gates for a public release

1. **Private staging.** Review infrastructure costs, build and scan the container, provision the approved private network and secret store, verify Apple capabilities, confirm a European provider project and retention settings, then validate the staging archive on a real phone. Start with synthetic traffic and sales off.
2. **Trust.** Review the actual data flow, third-party consent, account deletion, expired data and backup retention. Supply a public privacy policy, support contact and matching App Store disclosures. Confirm Apple's [keyboard and personal data requirements](https://developer.apple.com/app-store/review/guidelines/) and [privacy manifest reasons](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api). The included manifest is a starting point for the final review.
3. **Product quality.** Run each story above on-device. Verify that the app switcher covers sensitive views and returning to a different profile drops the previous screen. Check an invitation twice with different context, a firm refusal, a changed plan, private-to-group wording, edited examples, undo, rapid switching, a denied paste and lost network. Test actual chat apps where permitted. Publish and verify the optional iCloud shortcut before advertising one-tap Back Tap setup. Use the existing manual setup meanwhile.
4. **Reliability.** Run the deployed service with realistic arrival rates, long messages, real model latency, retries and slow clients. Confirm provider limits. Track p50 and p95 from copy to usable reply, aiming for about two seconds on typical messages. Review crashes, extension memory, saturation, incident alerts, key rotation, backups, restore, rollback and Apple event delivery. A private single-task pilot cannot establish 10,000-user readiness.
5. **Economics.** Use the [local calculator](../Evaluation/pilot.html) to compare actual provider spend to voluntarily measured inserted suggestions for exactly the same participants and trial window. Exclude unrelated traffic from the spend total. When those groups do not match, leave the result unreported. Include failed requests, guidance, language previews, long context, regional pricing, infrastructure, taxes and store fees. Measure retention and willingness to pay. Keep sales off until the free allowance, paid limits, localized price, subscription terms, restore, renewal, refund, deletion and chargeback paths have been validated independently.

## Data handling to verify

Chats and voice examples live in the device Keychain. Signed-out users of the same phone share one offline profile. Each signed-in profile has separate content. Old unassigned records stay hidden and can be erased. Signing out hides that account’s local records. Confirming account deletion erases that profile on the current phone before the service request. A second device can show its local copy while it is offline and the session is valid. Invalidation hides those records without physically erasing them. A recreated account cannot reopen them. The free service omits the separate purchase token from responses.

Requests can contain the approved excerpt, one-off direction and optional wording examples. Screenshot images stay local. The API requests non-storage from the model provider. Provider policies still apply. The service stores an opaque account identifier, encrypted Apple grant, hashed session tokens and request metadata. Request records expire after 48 hours plus cleanup time. Global daily totals persist for about a month. Staging database backups can outlive a deletion. Routine operational output is limited to aggregate HTTP and latency counts. Verify that infrastructure, crash reports, tracing and all integrations exclude content and credentials before accepting personal conversations.
