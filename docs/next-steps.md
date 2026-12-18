# NextBubble working plan

The first win is getting your words across in another language. The second is finding a response when the decision itself is hard. Both must preserve the speaker, constraints and your voice. The keyboard stays a full keyboard, the user inserts one message at a time and sends it themselves.

Start with a conversation the user drives. Keep the five discovery cards optional and require permission for learning. The hosted pilot uses Apple sign-in, a server-owned key and capped practice. Sales remain off.

## Before the next beta archive

- Both development builds passed signature and embedded profile checks on 18 December. The hosted app and both extensions use `group.com.jkalash.nextbubble`. The personal build uses `group.com.jkalash.smarttranslate`. Verify storage across processes on a real phone. Simulators isolate their storage.
- The previous 301 archive attempt has no verified export. Choose a fresh number. Refresh the Xcode-managed Store profiles during local export and verify all three distribution signatures before any upload.
- Apply the reviewed database schema and runtime permissions before enabling hosted links. Ship the matching reader and privacy notice. Verify a real round trip and revocation.
- Check [sponsored practice](../Service/practice.md) with an allowed build and App Attest. Standard beta introductions remain offline by default. Verify sign-in transfer, recovery and deletion on a device.
- Complete the [blind comparison](bubbleprint.md#before-release). Synthetic tests do not establish voice fidelity. Update the gallery to match My Bubbleprint before publishing.

## What to validate first

The first audience is people regularly texting across a language gap. Start with English and Spanish in both directions. Test two distinct needs with the same keyboard.

1. **I know what I mean.** Let me understand their message, write my own answer and check the preview without losing my draft. Measure whether I needed another app, what I had to correct and whether I came back. A fluent bilingual reader checks meaning in both directions.
2. **I’m unsure what to say.** Offer help with an awkward conversation in a language I already speak. Check whether the choices respect earlier turns and my decision. Include “none helped” and “I preferred my own draft” as valid outcomes.

Use the [single phone session](onboarding-device-check.md#short-acceptance-pass) for initial usability. In the pilot, ask returning users which task they chose again without prompting. Record only task and outcome, with permission. An insertion cannot prove a send or retention. The founder’s experience is one observation. Assess repeat use and willingness to pay with people outside the project before pricing.

Keep Lebanese Arabizi as a separate stress test for code-switching, script and speaker identity. No founder dialect exercise is required to evaluate the first product. Investigate shared defects wherever found. Require fluent validation before claiming dialect support. Hold production translation changes for the agreed quality gates and approval.

## Quiet companion V2

The [native V2 flow](quiet-companion/README.md) replaces the three-way opening. One Start button opens Maya. Three replies lead to an opt-in, keyboard and Full Access instructions, live keyboard practice, Apple sign-in on hosted builds, Lucía’s copy exercise and Home. The screenshot walkthrough is available after setup.

Home shows a single repair when needed. **How you text** holds learning, **People** holds explicitly saved conversations, and **Account and plan** holds access and usage. **What it can do** demonstrates one feature at a time. The old three demos, permission inventory and separate learning controls are historical.

## Multilingual first run

Use the first supported iOS language for a new reader. Keep “Explain messages in” optional under Start and available in Account. Automatic follows iOS again. Do not infer this setting from region, keyboard layout, a single pasted message or a person's name. Keep interface controls in the app language. The reader choice determines Maya’s language and what meanings are for. Let each conversation determine the reply language. Support English, Spanish, French, Italian, Portuguese and German. These choices do not establish translation quality.

- [x] Run Spanish from Welcome to Home using simulated permissions. Run English controls with Spanish selected through Maya’s opener.
- [x] Check the hosted instruction language for each of the 36 reader and chat pairs and package all six locales in the free and purchase simulator builds.
- [ ] Verify on the [single device pass](onboarding-device-check.md#bilingual-first-run) that an actual sign-in keeps the chosen language, app and keyboard agree, language changes preserve drafts, and switches between real chats discard stale suggestions.
- [ ] Have bilingual testers check the meaning in both directions. Check accent input, pronouns, dates, slang and corrections. Keep the existing translation approval gate.

## Latest external beta candidate

Build **297** from `e3d59f1` is the free hosted TestFlight candidate. The signed export and verification receipt are under `build/TestFlight/297`. The development build from that revision was installed and launched. On 17 December Apple showed 297 waiting for review for Website Beta. Keep the optional preview separate from checkout. The later preview fix and the purchase-only learning switch need a later build. See the [release review](release-readiness.md) for measured results and service blockers.

## Earlier development candidate

Personal build **291** from `a735aa449d58` was signed, installed and verified running on the paired iPhone. The local tag is `iphone-build-291`. It supersedes 289 and includes both Settings return and first paste fixes. It predates multilingual first run and does not contain RevenueCat. Use a newer hosted candidate for the consolidated device session.

## Payment priority

The combined beta and purchase notice from `aa0be49` is live at https://nextbubble.app/privacy. The website at `a347f01` has no email signup. After Apple approves a joinable Website Beta build, confirm the group link in App Store Connect and publish the direct-link package. Check operator details, transfers and retention before wider distribution. Revisit the notice before enabling sponsored practice, changing provider deletion or launching paid sales.

The [optional subscription-only sandbox](revenuecat-sandbox.md#optional-subscription-only-rehearsal) is for comparison with daily free access. Keep the pilot free. In internal trial-first builds, show the offer after practice. Keep public launch policy open until the rehearsal.

1. Rehearse the [offer](subscriptions.md) with synthetic eligibility and prices. Verify both plan choices, return from dismissal, restore, pending approval, trial expiry and grace. Block checkout while entitlement status is uncertain.
2. Capture the real eligible offer with each plan selected and attach each to its own [subscription review record](subscriptions.md#subscription-review-handoff). Keep availability off until launch approval. Both Apple products matched `nextbubble_pro` and the monthly and annual packages of `default`. Verify durations and trial eligibility on device because the RevenueCat catalogue returned null durations.
3. Rehearse [sandbox verification](revenuecat-sandbox.md) on the separate Frankfurt QA service, including Apple sign-in, webhook replay, access limits, revocation and account deletion. Validate capacity without simultaneous simulator builds.
4. Check the [live purchase revision](release-readiness.md#deployment-boundary-checked-17-december-2026) and use [signed internal build 300](release-readiness.md#internal-purchase-qa-300--c90998f) for acceptance after distribution approval. [Build 298](release-readiness.md#internal-purchase-qa-298--2075223) is historical and lacks the checkout fixes. After privacy review and distribution approval, run the [phone checklist](onboarding-device-check.md) with eligible and returning accounts. Require explicit approval for external distribution, price changes, trial activation and live billing. Sales stay off.


| Phase | Implemented across the relevant targets | Remaining decision or verification |
| --- | --- | --- |
| 0. Reliability | Archive recovery waits for the replay outcome. OpenAI powers live practice. Offline practice is scripted or authored by the user. Practice rejects the observed English to Arabizi ability reversal before charging the signed-in allowance. | The narrow veto does not prove grammatical correctness or cover the production translation path. |
| 1. Learning | Opt-in automatic edits in the device Keychain. Maximum 40 pairs with 90-day expiry. The device filters both sides, derives language-specific hints and applies supported spelling and short phrase changes to replies and Polish after two distinct corrections. A single message can teach several supported shortcuts. Reversing one leaves the others intact. Two distinct emoji-only edits at the ends of otherwise unchanged suggestions can guide future replies and Polish. Inspect, pause or delete in **How you text**. | Digit-bearing edits stay out of the archive. Practice can count known Arabizi words in authored lines as aggregate evidence. No free-form tokens, times, codes or amounts qualify for the numeric exception. The same opt-in covers aggregate typing counters. No broad word collection, remote edit archive or private example seed in this build. |
| 2. Voice test | [Retest report](../Evaluation/voice-trial.md#edit-pair-retest). The candidate cannot hit the minimum win count. | Hold. Before a replacement ships require at least 18 wins in 30 blind choices, at least 29 faithful meanings, fewer than 6 neither votes, no critical errors and under 500 ms added delay. Include a consenting real writer in the next evaluation. |
| 3. Practice | Maya starts with a fictional situation. Three authored replies teach aggregate habits when accepted. A configured online session needs practice consent. Offline dialogue is scripted. | Check that the summary matches the user’s input. Three lines cannot prove a voice match. |
| 4. Setup | One Settings trip for keyboard and Full Access, then verify in the field. AI help requires a separate choice. Transferring guest patterns requires confirmation after sign-in. A tagged copy cannot prove cross-app access. | Verify iOS prompts, denied paste and recovery on device. Relaunch restores the chapter and drops unsaved text. |
| 5. Context | Saved history requires a tap. Explicit grammatical address belongs to the chosen chat, never inferred from a name. Namesakes and changed histories require a fresh selection. A draft insertion rechecks the context. Personal replies recheck the selected chat and manual profile fields before each request, including the writer after planning. A one-off paste into a saved chat retires the older clipboard preview. Multiple bare answers after a hidden question still need the earlier exchange. | Try two similar names and mixed-language threads. Wrong attachment blocks release. Confirmed facts must stay scoped. |
| 6. Decisions | Show interest, Keep it open, Make plans, Wrap it up and custom direction use the approved context. Preserve the choice through planning and writing. Prior refusals take precedence. Check for explicit stops split across incoming bubbles. | Verify different actions in real conversations and respect boundaries. |
| 7. Measurement | Optional local counts cover insertions, first observed edit size, source, timing and active days. The companion has separate optional crash and usage sharing. A reply snapshot requires another tap. See [integration checks](integrations.md). | A missing edit is inconclusive. Measure cost per useful result in the pilot. |
| 8. Pilot | Service and simulator fixtures use separate test databases. [App Attest and spending controls](../Service/practice.md) are implemented for the private pilot and off by default. | Verify production attestation on a physical TestFlight installation, real provider and Apple configuration, deployed load and store behavior. No anonymous public subsidy. |

Start with the [short phone pass](onboarding-device-check.md#short-acceptance-pass). A failed personalization experiment should never require a user to grade translations in a language they do not speak.

## Product decisions

1. **Check meaning before style.** Keep generation on OpenAI, with local filtering and deterministic formatting. The first personal exercise recorded four of five English suggestions good enough to send and zero of five mixed-language ones. A preference or unchanged insertion cannot prove exact voice or a send. In the fresh synthetic retest 14 of 30 comparisons were identical. At most 16 could win against a predeclared 18. Keep automatic edit pairs out of model requests. Investigate speaker and mixed-script errors separately. Require fluent review for a language claim.
2. **Learn without a queue.** One explicit choice. Capture only verified edits of NextBubble suggestions. Store a bounded set on the phone for up to 90 days. Filter both sides, scope to the profile, support pause, deletion and erase. Use one learning choice for aggregate typing and verified corrections. Treat corrections as stronger than authored drafts, and picks only as preference evidence. Keep per-chat examples and explicit general examples separate.
3. **Let the user drive onboarding.** Give Maya three original replies. Show observable habits and offer one learning decision. Keep skip, accessibility and offline recovery. No scene picker or compulsory language grading.
4. **Transfer to the keyboard.** Combine installation and Full Access instructions, verify with real use, combine paste exercise and permission guidance, and let people defer screenshots without an endless setup reminder. Keep mode and sign-in explicit. No requested Photos access. Preserve practice through setup without silently copying a profile to a different account.
5. **Context first.** Keep screenshot title plus overlap and the one-tap saved context offer. Check duplicates, new fields, expiry, loose copies, edited speakers and missing questions. Record confirmed events and changes of plan, never assumptions about a person. Keep relationship-specific voice under explicit control.
6. **Four reply decisions.** Show interest, leave it open, make plans, or close politely. Each should change the intended action. Keep custom direction and second opinion. Respect prior refusals, uncertainty and no-contact. Never attach a saved chat just because a goal was tapped.
7. **Measure real usefulness.** Separate readiness, preference and fidelity. Count insertions, observed edits and approximate edit size without text in diagnostics. Measure time to first useful output, cost per insertion and repeat use. Check normal-speed typing, two thumbs, globe, emoji, autocorrection, selection and copy in real apps.

## Release and business

- **Daily limits.** The [hosted keyboard](release-readiness.md#daily-reset-times-in-the-keyboard) shows the affected tool and local reset time directly. Pending requests remain retryable. Compare the time against **Account & plan** in the [phone session](onboarding-device-check.md#additional-hosted-checks-in-the-same-visit).

- **Paid capacity remains open.** In the [three-session day](revenuecat-sandbox.md#a-day-with-10000-paid-accounts), 664 of 10,000 simulated paid users missed verification at least once. During the assumed 15-minute evening peak, 6.16% of visits lacked current proof despite every manual refresh succeeding. Replaying that day at a hypothetical 720 RPM instead of 480 eliminated all 1,025 misses without extending access. Check actual provider capacity before changing the ceiling. The [paired recovery workload](revenuecat-sandbox.md#paired-translation-and-reply-recovery) improved from 9,501 to 10,000 complete pairs with 500 accounts needing verification. The [competing background check](revenuecat-sandbox.md#background-checks-competing-with-replies) improved from 9,502 to 10,000 complete pairs with the same simulated budget. In the [synchronized recovery test](revenuecat-sandbox.md#synchronized-subscription-stress-test), 56 of 10,000 forced rechecks succeeded with the default budget. All 10,000 completed with a simulated higher limit. Verify the actual quota and peak demand, agree sufficient capacity or validate an alternate entitlement strategy and retest before enabling sales.

- [RevenueCat sandbox](revenuecat-sandbox.md) has local simulator and synthetic service coverage. A separate [erasure worker](revenuecat-sandbox.md#sandbox-account-erasure) has passed a synthetic rehearsal and remains off. Frankfurt purchase QA has separate credentials and passed direct synthetic webhook checks. Verify RevenueCat delivery, the purchase privacy notice and the [existing record upgrade](testflight.md#hosted-upgrade-rehearsal) before expanding access. Keep sales disabled.
- [Subscription proposal](subscriptions.md) covers the launch offer, testing access, the account flow and the separation between RevenueCat and the current StoreKit implementation. Apple has Spain reference prices of €4.99 per month and €39.99 per year with one week free on both. Availability is off. Keep the existing free pilot unchanged.

- [Build 284 evidence](release-readiness.md#local-build-284) covers **Meaning in context** in screenshot replies. The [one-turn comparison](../Evaluation/profile-study.md#when-the-same-words-mean-different-things) found a speaker reversal when a preceding message was added to translation. Keep translation unchanged and show the existing interpretation separately.

- [Pilot checks after build 283](release-readiness.md#pilot-checks-after-build-283) cover two conversations with the same name, the practice partner’s response to earlier lines and the [interactive preview](../showcase/index.html). Use total sponsor spend and reserved attempts from the same window in the [pilot calculator](../Evaluation/pilot.html). Before activation, verify that live alarms and database readiness cover the actual service behind the private hostname.

- [Build 283 evidence](release-readiness.md#local-build-283) covers split refusals, linked messages in long histories and screenshot previews. The keyboard can now keep a qualifier with the line it modifies. The model and prompt are unchanged. Separate [offline reviews](../Evaluation/README.md#fluent-review-of-saved-translation-contrasts) are available for bilingual readers. Their judgments remain outstanding.

- [Build 282 evidence](release-readiness.md#local-build-282) covers the order of practice corrections, mixed-language hints and the keyboard’s next suggestion after two short edits. These tests demonstrate supported shortcuts. Broader phrasing and translation quality still require independent evaluation.

- [Build 281 evidence](release-readiness.md#local-build-281) covers private practice fields, the unsent draft check and safer local shortcuts. The [48-source comparison](../Evaluation/profile-study.md#speaker-and-commitment-checks) found speaker, uncertainty and script errors across the tested routes. Leave the production translator unchanged. Preserve the fresh blind set for a candidate that has first cleared meaning checks.

- [Build 280 evidence](release-readiness.md#local-build-280) covers the privacy fix and combined keyboard, practice and service checks. The [three-message experiment](../Evaluation/profile-study.md#three-message-practice-comparison) used only closed style labels and fictional material. The next quality gate is preserving uncertainty, speaker and language across contrasting messages. Check even the outputs that the grader accepted before asking people about style.

- After build 279, [the profile experiment](../Evaluation/profile-study.md) tested six configurations. Relevant worked examples changed wording but no candidate passed the meaning stress test. Keep automatic edits local and production translation unchanged. Require a deployable source of style examples before a fresh blind comparison.

- [Build 279 evidence](release-readiness.md#local-build-279) covers the reply prompt revision, saved-answer review and sponsored budget checks. Use the live suite after relevant changes, offline tests on every commit and blind review for sendability. The practice exercise collects preferences. It does not establish that personalized translation works.

- [Build 278 evidence](release-readiness.md#local-build-278) covers the practice rewrite, reply direction, hidden questions and the stricter private pilot activation check. Review the combined build before considering distribution.
- [Build 277 evidence](release-readiness.md#local-build-277) covers local learning, saved chat isolation, paste recovery, the practice allowance and the simulator service contract. Hold the single physical pass for a configured hosted candidate.
- [Verified after build 275](release-readiness.md#private-pilot-checks-after-build-275) — shared service and app limits, export identity, notification routing checks, a reduced free image and repeat load and recovery drills. [Pilot help](pilot-help.md) and [privacy](pilot-privacy.md) are unpublished drafts. Operator review, real credentials, a hosted signed candidate and live verification are outstanding.

- Keep the delayed replay case in recovery checks. Repeat Swift, service and keyboard tests before shipping. Keep sales disabled. Check accessibility and real device flows against [the phone checklist](onboarding-device-check.md).
- Private EU pilot only. Hosted OpenAI key, capped intro cost, daily limits, installation abuse protection, Apple identity, consent, deletion, database, backups, restore, monitoring and load. Use server-issued one-use challenges, Apple proof and counter checks before reserving an introductory attempt. Keep the approved build list and daily cost ceiling under operator control. No public promotion, deployment or charging on local evidence.
- Test English and Spanish first. Include informal bilingual dating, everyday logistics, relationship uncertainty and mixed-language family chats without app-specific presets. Add Portuguese and multilingual Arabizi claims only with evidence. Test whether more data, another model or training improves a held-out task before investing.
- Validate free allowance, paid conversion, store disclosures, renewal and offline recovery after pilot costs are measured. Include [sponsored acquisition costs](../Evaluation/pilot.html) once, separately from ordinary keyboard use. Keep pricing open. See [release gates](release-readiness.md) for what still requires real infrastructure and a physical device.
