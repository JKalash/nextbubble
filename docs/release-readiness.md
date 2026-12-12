# NextBubble release review · 12 December 2026

**Decision: ready for a private staging rehearsal once accounts are configured. Public distribution and charging remain blocked.** The private deployment is prepared locally. No AWS resources were created, no Apple products were published and no subscriptions are offered in this environment.

## What the product should do

Help someone understand an exchange and find a next message in their own voice. Each suggestion is a single editable message. A decision to leave the exchange alone is a valid outcome. The app never sends the message.

| Story | Implemented behavior | Evidence and remaining work |
| --- | --- | --- |
| First use | Try plans, Spanish and mixed signals offline. Choose automatic or tap-only. Practice before live access. | Simulator walkthrough passed. Complete setup on a fresh device with and without Full Access. |
| A copied invitation | Three choices prompted to leave the decision open, show conditional interest or decline. Swipe one at a time. | Simulated response checks. Grade all options on real hosted outputs, including no invented time or location. |
| Plans changed | Reason over up to 48 approved turns and 24,000 characters, preserving an earlier correction when it fits. | An earlier decision survived 26 intervening lines in request construction. A long message can still exhaust the budget. |
| Ambiguous “yeah” | Ask for the missing question. Never silently attach someone’s history. | Keyboard host verified zero requests for the isolated copy. |
| Screenshot | Share → NextBubble → Use in keyboard. Correct text and speaker labels or exclude lines. Only separately opted-in, clear screens in an empty field can start automatically. Back Tap stays manual. | Vision checked two fictional screenshots. Test different scales, themes, group headers, protected content and 3rd-party chat layouts on real devices. |
| Trusted history | A title plus matching message sequence can suggest a saved chat. Choosing it is explicit. A new copy clears uncertain identity. Keep is separate. | Synthetic overlap, omission, expiry, duplicate name, field switch and stale selection tests. Reconfirming a person sometimes costs an extra tap. |
| Draft and language | Default to a supported device language, infer the other language and stream meanings separately. Draft translation waits for an edit and explicit replacement. Undo restores the original. | English and Spanish are the initial test pair. French, German, Italian and Portuguese also have detection. Check real translations in both directions. |
| Unclear intentions | Request guidance for an approved exchange or provide one private direction in the expanded panel. Results and instructions expire with context. | Retry and context reuse tested. Have humans grade boundaries, uncertainty and appropriate nonresponse. |
| A private chat becomes a group request | Tell the assistant to draft for a new audience, omit private details and preserve corrections. | Prompt instruction only. Include a human privacy review before expanding the pilot. |
| Mixed Lebanese Arabizi | Preserve Latin script, negations, times and familiar wording. A single term does not switch the language. Sensitive-looking digit strings can require manual paste. | Heuristics only. Evaluate English and French code-switching with fluent users before making language claims. |
| Personal voice | Add examples or tap Remember on an edited insertion for a chosen person. Undo and forget are available. The hosted account screen can also erase saved chats, examples, the pending capture and diagnostics together. It turns off automatic suggestions and leaves the account in place. No cleared-field learning. | Pasted examples and per-chat examples are supported. A private development bank stays out of distributable bundles. No further training planned until held-out testing demonstrates a wording gap. |
| Typing | Familiar keys, popups, hold delete, caps lock and sliding accents. Common English and Spanish typos have conservative local corrections. Hold Space to change the preference. | Tests include Backspace undo and unmodified special fields. Physical typing quality, iPad and accessibility still need device review. |
| Live service | Sign in with Apple, then separately allow sharing. Device-only session storage. Bounded server operations, daily allowances, refunds for pre-stream provider failures, explicit account deletion and revocation. | No live credentials in the repository. Hosted tests cover session expiry, stale authorization errors, cross-account purchase rejection and no developer-key fallback. |
| Paid access | The app can show a StoreKit subscription, restore and manage it. The service verifies the transaction, account binding and current status. | Disabled for private EU staging. Product creation, sandbox testing, final pricing and any sale require separate work and approval. |
| Diagnostics | Optional on-device counts of logical requests, replies, insertions, first edits and explicit dismissals. Off by default. Turning off removes the counts. | Average time begins when a reply request starts. Clipboard wait and keyboard switching require separate measurement. No send inference. |

Older exploration of app-specific modes, automatic collection, whole chat imports, screen recording and translation-first settings is superseded. Preserve host-independent context, explicit choices and a working offline keyboard.

## Measured locally

| Check | Result |
| --- | --- |
| Swift checks | 239 Core, 49 Voice, 284 Typing and 23 Metrics checks passed. Private bank intentionally skipped. |
| Simulator | 18 keyboard checks in the combined working tree, 9 checks in the separately compiled hosted test application including an iOS-to-service round trip, 4 companion UI flows. Two typing cases run in both configurations. |
| App bundles | Both Release variants built for Simulator without signing. The hosted app and both extensions also passed an unsigned physical-device build. The hosted structural check rejected missing addresses and passed with non-routable fixture addresses. |
| Service | 18 tests passed using synthetic identities, keys and model responses with a real disposable PostgreSQL database. The production entry point passed a verified TLS startup test with a restricted database role. |
| Load exercise | 10,000 synthetic accounts, one HTTP reply request each, 32 in flight. Four local runs produced 2,426–2,787 requests/s and 24–28 ms p95. Apple and model networking were substituted. These runs exclude internet latency, real inference, regional capacity, mobile networks and failover. |
| Paced load | 500 requests at 25/s with a fixed 2.2-second provider delay. 0 errors, 56 in flight at peak, 2,205 ms median and 2,208 ms p95. A separate 80-request burst admitted 64 and returned capacity errors for 16. The next request succeeded. The private pilot deliberately limits concurrency to 12. |
| Deployment | CloudFormation validated offline for eu-west-1. The local Docker daemon was stopped. The packaged image and CI run remain unverified. |

Passing a simulator UDID to the service suite starts a loopback-only server in the test harness. The real Swift client exercises challenge, synthetic sign-in, opt-in, streamed translation, replies, refinement, guidance, limits and account deletion against the actual API and PostgreSQL. Only the test copy uses HTTP on loopback. Real Apple and AI traffic is excluded.

The dedicated keyboard test host exercises a UIKit text field, private clipboard and simulated HTTP responses. The combined run includes concurrent paste-permission edits from another workstream. Commit `8e5bd2a` includes those clipboard implementation edits alongside the one-off reply direction. The UI tests cover real SwiftUI views with fictional content. The simulator account flow covers a missing deployment, not a live Apple login.

## Reproduce

Use Xcode and XcodeGen on macOS, Node 24, PostgreSQL 17 tools and OpenSSL 3. Set `DEVICE` to an isolated iPhone simulator UDID. These tests use no paid provider calls.

```sh
./scripts/check.sh
./scripts/check-keyboard.sh "$DEVICE"
./scripts/check-keyboard.sh "$DEVICE" hosted
bash scripts/check-companion.sh "$DEVICE"
npm ci --prefix Service --ignore-scripts
PACED=1 BENCH=1 bash Service/check.sh "$DEVICE"
bash Service/smoke.sh
cfn-lint -r eu-west-1 -t Deployment/eu-staging.yaml
```

[Private EU deployment](../Deployment/README.md) covers the host, roles, secret fields, network, startup and rollback. [Apple configuration](../Service/Apple.md) covers actual credentials, staging and purchases. The checked-in NextBubble project remains the developer build. Generate the hosted project separately with `xcodegen generate --spec hosted.yml`.

## Gates for a public release

1. **Private staging.** Review infrastructure costs, build and scan the container, provision the approved private network and secret store, verify Apple capabilities, confirm a European provider project and retention settings, then validate the staging archive on a real phone. Start with synthetic traffic and sales off.
2. **Trust.** Review the actual data flow, third-party consent, account deletion, expired data and backup retention. Supply a public privacy policy, support contact and matching App Store disclosures. Confirm Apple's [keyboard and personal data requirements](https://developer.apple.com/app-store/review/guidelines/) and [privacy manifest reasons](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api). The included manifest is a starting point for the final review.
3. **Product quality.** Run each story above on-device. Check an invitation twice with different context, a firm refusal, a changed plan, private-to-group wording, edited examples, undo, rapid switching, a denied paste and lost network. Test actual chat apps where permitted. Publish and verify the optional iCloud shortcut before advertising one-tap Back Tap setup. Use the existing manual setup meanwhile.
4. **Reliability.** Run the deployed service with realistic arrival rates, long messages, real model latency, retries and slow clients. Confirm provider limits. Track p50 and p95 from copy to usable reply, aiming for about two seconds on typical messages. Review crashes, extension memory, saturation, incident alerts, key rotation, backups, restore, rollback and Apple event delivery. A private single-task pilot cannot establish 10,000-user readiness.
5. **Economics.** Compare actual provider spend to voluntarily measured inserted suggestions over the same trial window. Include failed requests, guidance, language previews, long context, regional pricing, infrastructure, taxes and store fees. Measure retention and willingness to pay. Keep sales off until the free allowance, paid limits, localized price, subscription terms, restore, renewal, refund, deletion and chargeback paths have been validated independently.

## Data handling to verify

Chats and voice examples live in the device Keychain. Requests can contain the approved excerpt, one-off direction and optional wording examples. Screenshot images stay local. The API requests non-storage from the model provider. Provider policies still apply. The service stores an opaque account identifier, encrypted Apple grant, hashed session tokens and request metadata. Request records expire after 48 hours plus cleanup time. Global daily totals persist for about a month. Staging database backups can outlive a deletion. Routine operational output is limited to aggregate HTTP and latency counts. Verify that infrastructure, crash reports, tracing and all integrations exclude content and credentials before accepting personal conversations.
