# NextBubble privacy for the free hosted pilot

**Unpublished draft for operator review.** Complete the checks below before inviting testers. Do not use this repository page as the app’s privacy URL. The personal development build connects differently.

## Draft notice for participants

**Who runs this pilot** — [operator name, address, privacy contact, effective date]. See [pilot help](pilot-help.md) for instructions. Use fictional messages during testing. Avoid sharing passwords, codes, sensitive information or other people’s private details.

### When your words leave your iPhone

You can try the guided lessons and write both sides of a practice chat offline. Typing works without Full Access. Full Access lets the keyboard connect to our service and use the clipboard with iOS permission. The keyboard cannot read the surrounding chat in another app. To prevent a second keyboard from processing your private practice text, the companion asks iOS to keep third-party keyboards out of its fields except during the keyboard setup exercise.

- **Live practice.** Choosing **Start with OpenAI** sends your scene, practice messages, requests for help and style hints through our service to OpenAI. Drafts are shared when you ask for help. Your optional final rewrite stays on your phone unless you choose Learn with OpenAI. Sponsored practice, if offered, works before sign-in.
- **Choosing during setup.** The suggested “Automatic help & learning” option alone grants nothing. After sign-in, **Allow all** starts live help for the sources described below, typing and edit learning and local measurement. It also enables any optional diagnostic services shown in that prompt. **Choose individually** lets you use live help with just the options you select. **Keep live replies off** skips this permission. iOS controls keyboard and paste access separately.
- **Live keyboard help.** After signing in with Apple, choose whether to **Allow live replies**. Our service sends OpenAI the material needed for the request. That can include messages from both speakers, your selection or the visible part of the current line before the cursor, languages, your instructions, style hints and examples you saved on purpose. Asking for a second opinion sends context again. Choosing a saved conversation can add earlier messages, how you address that person and wording saved for that chat.
- **Automatic help.** With **When I copy**, new copies and paused drafts in another language can go to OpenAI while the keyboard is open. This can include something you never intended to send. For manual help, open **What it does** and make sure **Help when I copy or pause a draft** and **Help with highlighted text** are both off. Highlighted text can be enabled separately.
- **Screenshots.** Share a screenshot to let NextBubble read it on your iPhone. No Photos permission is needed. The image stays on the device. With automatic help on, sharing a clear screenshot can send recognized text through our service to OpenAI when you return to the keyboard. Crop out private details before sharing. The latest temporary capture is available for up to ten minutes. Expired text is cleared when checked. Saving a conversation keeps a separate copy of the text.

In **Account & plan**, turn off **Allow live replies** to stop future live keyboard requests on this iPhone. This cannot recall information already sent. You decide what to insert and send in the other app.

### Learning and controls on this phone

When you choose AI practice, OpenAI can use your three replies to suggest your first Bubbleprint before sign-in. You decide whether to keep the result. Offline practice stays on your phone.

Learn with OpenAI is a separate choice. When enabled, NextBubble keeps a protected history of eligible writing on this iPhone until you delete it. Each review can send up to 200 filtered entries, including unsent drafts, both versions of corrections, relevant patterns and forgotten topic identifiers to OpenAI through our service. Each update uses one guidance request. You can inspect or clear the next sample. Turning this off clears pending drafts and stops future updates. It cannot recall requests already sent.

Your Bubbleprint, including short quotes, stays on this iPhone until you remove it. Relevant observations, vocabulary and checked synthetic examples can accompany writing requests when enabled. Sharing a card sends the words you preview. Copy my style places your instructions on the clipboard for five minutes. Exporting saves a readable file with your patterns and optional quotes. Keep it private. Restoring replaces the current Bubbleprint and pauses OpenAI learning. Deleting your profile does not delete exported files or shared copies.

An offline QR code shares a compact profile. An encrypted link lets anyone with the full link read and save a copy. Our service stores the encrypted export and links it to your account for revocation. Links expire after seven days by default and at most 30 days. Revocation stops future downloads once the service receives the request.

The app and keyboard share the Bubbleprint through a protected App Group file and use Keychain for other profile data. Someone using the app while signed out can see the signed-out profile. Signing in keeps account data separate. **Allow all** does not copy earlier practice. During setup, **Keep my voice** adds only this exercise’s patterns, choices and edits to your signed-in profile on this phone. **Turn on learning and copy** also enables future edit learning. **Leave practice separate** skips the copy and keeps your current settings. Leaving edit learning off in **Choose individually** skips the copy automatically.

- In **What it does**, **Learn from my edits** keeps up to 40 eligible suggestions and your changes, even unsent ones. An edit includes its source, date, language and whether it belongs to a mixed-language exchange. It doesn’t attach a contact or the surrounding conversation to the edit. If you save practice habits, we can also keep pattern and preference counts. Practice patterns and saved edits expire after 90 days. Expired records are cleared when accessed. **Learn from my typing** keeps separate pattern counts until erased. Live help can use style hints. These edits stay on your phone unless you choose Learn with OpenAI.
- Turn learning off to pause. In **What it knows**, use **Delete edit** for one example or **Forget all automatic learning** to clear automatic learning. Remove manual examples and saved conversations separately. Deleting a conversation removes its examples.
- **What it does** → **Privacy and data** → **Measure replies on this iPhone** counts activity, delays, insertions and observed edit sizes locally. It cannot tell whether you pressed send. Turn it off to erase the counts.

### Optional diagnostics and app usage

These services stay off until you approve them during setup or in **Privacy and data**. Each has its own switch. They apply to the app on this iPhone, independently of sign-in, learning, local measurement and AI access. Some builds disable both switches.

- **Share crash reports** sends crash stacks and app and device diagnostics to Sentry. Sentry may estimate a location from the connection.
- **Share app usage** sends app opens and setup milestones to TelemetryDeck. Each event includes a timestamp, app ID and an identifier derived by hashing a random installation ID with the app ID. If you also measure replies locally, tapping **Share these three counts** sends a snapshot of total requests, insertions and observed edits. It excludes response times. An insertion does not confirm that you sent a message.

These reports exclude conversation text, drafts, screenshots and clipboard contents. Turning each switch off stops new sharing with that service. Turning off usage sharing also removes the local analytics identifier. Providers may retain reports already sent. [Insert verified processing locations, retention periods and deletion procedures for each enabled service.]

### What our service keeps

The pilot is designed to use Apple for sign-in and installation verification, AWS for hosting and OpenAI for language assistance. Our service processes message text to answer you. It has no database of messages or generated answers. It asks OpenAI not to store completions. [OpenAI’s separate data controls](https://developers.openai.com/api/docs/guides/your-data) cover provider processing and possible safety retention. [Insert verified provider terms, retention, locations and transfer safeguards.]

| Purpose | Records and normal retention |
| --- | --- |
| Sign-in and abuse prevention | The service processes your network address. For sign-in it counts attempts under a code that changes each minute. A sign-in challenge expires after five minutes. |
| Account access | A coded account identifier and encrypted Apple credential while your account exists. Session token digests expire after 30 days. |
| Allowances | Request identifier, type, time and status linked to your account for 48 hours. Daily service totals last about a month. |
| Sponsored practice, when enabled | Apple verifies the installation. Challenges expire after two minutes. We keep a public key, coded installation identifier, build and counter for 30 days after the last accepted request. Installation counts last 30 days and coded daily network counts last two days. These records are separate from accounts and stay out of AI requests. |
| Reliability and recovery | Numeric service logs and automatic database backups are configured for seven days. Aggregate monitoring and separate snapshots can last longer. [Insert verified durations.] |

Service cleanup normally runs every ten minutes. Outages can delay removal.

### Erasure and questions

**Sign out** hides account chats on this iPhone. **Erase chats and wording** clears the current profile’s local data. Repeat separately for a signed-out profile. This leaves your account, original screenshots and messages in other apps intact.

**Delete account** clears that account’s local profile on this iPhone even offline. Reconnect and choose **Try deleting again** if deletion was unconfirmed. There is no automatic retry from the phone. Once confirmed, our service removes your account, sessions and associated usage. A coded identifier and encrypted credential can remain until Apple disconnects or cleanup runs after seven days of retries. During that time you may need to wait before signing in again. Independent practice counters, totals and backups follow their own schedules. Clear local copies on other phones separately.

[Insert applicable rights, how to make a request or withdraw permission, complaint route, and the remaining verified details below.]

## Operator checklist before distribution

- [ ] Replace every bracketed item. Review the [EU information duties, Articles 13 and 14](https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX:32016R0679) with counsel. Confirm operator and representative details, privacy officer if applicable, purposes and legal basis per activity, required versus optional data, rights, recipient roles, support retention, age policy, other speakers’ data, sensitive content, safeguards and complaint routes. Document how requests from someone quoted in a chat are handled. Test the support address.
- [ ] Verify the actual project, models and endpoint against [OpenAI’s data controls](https://developers.openai.com/api/docs/guides/your-data). The default abuse-monitoring period can reach 30 days with exceptions. Check applicable approvals, retention exceptions and data sharing. The [regional request code](../Service/ai.mjs) and `store:false` alone cannot establish residency or zero retention.
- [ ] Reconcile the [schema](../Service/schema.sql), [cleanup](../Service/store.mjs), [Apple deletion queue](../Service/Apple.md), [installation budgets](../Service/practice.md) and [AWS configuration](../Deployment/eu-staging.yaml) with the running service. Check ingress, logs, alerts, support and crash handling for content, credentials and identifiers. Verify monitoring retention separately. Record snapshot owners and expiry, including snapshots on replacement or deletion. Test deletion through a restore.
- [ ] Check the exported archive and every consent route with fictional data against [Apple’s keyboard and data-sharing rules](https://developer.apple.com/app-store/review/guidelines/). Verify permission before sharing with AI, offline typing, independent selection controls, revocation, practice with and without sponsorship, profile separation and deletion after reconnect.
- [ ] Confirm the enabled Sentry and TelemetryDeck projects, recipients, locations, retention and deletion process. Verify the signed app’s traffic with fictional content before consent, with each switch enabled independently, after a manual snapshot and after withdrawal. Check for any user text or identifiers outside the disclosed fields.

- [ ] Reconcile **App Store Connect** with [Apple’s privacy definitions](https://developer.apple.com/app-store/app-privacy-details/), the [app manifest](../App/PrivacyInfo.xcprivacy), [keyboard manifest](../Hosted/Shared/PrivacyInfo.xcprivacy) and [export checks](../scripts/check-release.py). Both declare User ID, Emails or Text Messages, Other User Content and Product Interaction. Only the app declares Device ID. Those fields are marked linked for app functionality, without tracking. The companion app additionally declares optional crash/diagnostic data and analytics purposes for device identifiers and product interactions. Remote diagnostics and analytics support independent choices or explicit approval together during setup. The extensions contain neither integration. Check these choices against the actual enabled features, including sponsorship, Apple and provider practices. Review personalization, analytics, performance data, support and coded network addresses separately. Verify local-only share processing and required-reason APIs. Revisit purchases before any paid build.
- [ ] Publish only the approved participant notice and help at stable HTTPS URLs after authorization. Set `NEXTBUBBLE_PRIVACY_URL` to the notice, check that it opens without sign-in, and compare the signed export to the approved URL. Record the review date, responsible person, release build and configuration.
