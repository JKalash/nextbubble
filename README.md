# NextBubble

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-34766A) ![SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-F05138)
[![Codecov coverage on main](https://codecov.io/gh/JKalash/nextbubble/branch/main/graph/badge.svg)](https://app.codecov.io/gh/JKalash/nextbubble)

**An iPhone keyboard for texting across languages.** Write what you mean, see how it reads in their language, and edit it before you send. Stuck on a reply? Copy a message or share a screenshot to get ideas that fit the conversation.

[![Swift checks](https://github.com/JKalash/nextbubble/actions/workflows/checks.yml/badge.svg)](https://github.com/JKalash/nextbubble/actions/workflows/checks.yml)

[Website](https://nextbubble.app/) · [Join the iPhone beta](https://testflight.apple.com/join/SfjNaedV) · [Interactive tour](https://nextbubble.app/screens) · [Privacy and help](https://nextbubble.app/privacy)

## Build status

<!-- nextbubble-builds:start -->

| Channel | Latest record | Source |
| --- | --- | --- |
| TestFlight beta | [1.0 (297)](https://github.com/JKalash/nextbubble/releases/tag/ios/v1.0-beta.297) | [`e3d59f1`](https://github.com/JKalash/nextbubble/tree/e3d59f1022059393d7ec40a32c278c45dcd14e41) |
| Internal purchase QA | [1.0 (300)](https://github.com/JKalash/nextbubble/tree/ios/v1.0-qa.300) | [`c90998f`](https://github.com/JKalash/nextbubble/tree/c90998f2e2b1bc2eb32dc21c9c82ce6020344ec0) |
| Production release | No stable release yet | — |
| Beta API | [Last verified deployment](https://github.com/JKalash/nextbubble/deployments/nextbubble-api) | [`ab87994`](https://github.com/JKalash/nextbubble/tree/ab87994feedbfc11c2b46ac0a0971bc294e0b5a6) |
| Purchase QA API | [Last verified deployment](https://github.com/JKalash/nextbubble/deployments/nextbubble-purchase-qa) | [`55ab219`](https://github.com/JKalash/nextbubble/tree/55ab219979cf258c65eccf0c6111a03cb48384ec) |

<!-- nextbubble-builds:end -->

[All releases](https://github.com/JKalash/nextbubble/releases) · [Tags](https://github.com/JKalash/nextbubble/tags) · [Deployments](https://github.com/JKalash/nextbubble/deployments) · [Build history](docs/shipping.md#build-history)

Each source link opens the exact code for that record. Apple controls [TestFlight availability](https://testflight.apple.com/join/SfjNaedV). Internal purchase testing is separate.

## What the app looks like

<p align="center">
  <a href="https://nextbubble.app/screens"><img width="32%" src="marketing/app-store/export/en/iphone-6.9/01.png" alt="Translate your own text into casual Spanish"></a>
  <a href="https://nextbubble.app/screens"><img width="32%" src="marketing/app-store/export/en/iphone-6.9/02.png" alt="Understand an incoming Spanish message in English"></a>
  <a href="https://nextbubble.app/screens"><img width="32%" src="marketing/app-store/export/en/iphone-6.9/03.png" alt="Choose how to answer a tricky invitation"></a>
</p>

<details>
<summary>See the keyboard, translated replies and screenshot review</summary>

<p align="center">
  <a href="https://nextbubble.app/screens#MatchResult"><img width="29%" src="showcase/screens/MatchResult.webp" alt="Mira suggests coffee at three. The keyboard remembers you finish at five."></a>
  &nbsp;
  <a href="https://nextbubble.app/screens#SpanishPanel"><img width="29%" src="showcase/screens/SpanishPanel.webp" alt="Spanish reply options with their English meanings"></a>
  &nbsp;
  <a href="https://nextbubble.app/screens#ShareOmission"><img width="29%" src="showcase/screens/ShareOmission.webp" alt="Leave a private appointment out of a shared conversation"></a>
</p>

</details>

The [interactive tour](https://nextbubble.app/screens) uses fictional conversations and simulated replies. [Browse all screens](https://nextbubble.app/screens#gallery) · [How to update screenshots](CONTRIBUTING.md#screenshot-gallery)

[Setup](#try-it-first) · [Keyboard guide](#use-it-in-a-chat) · [Privacy](#what-stays-on-the-phone-and-what-gets-sent) · [Development](#set-up-the-development-build) · [Verification](#verification) · [Releases](#releases) · [Deployments](#deployments)

## Try it first

Check [TestFlight availability](https://testflight.apple.com/join/SfjNaedV) or [try the demo](https://nextbubble.app/screens) in your browser. The public beta is free and includes AI access.

Tap **Start** and reply to Maya three times. Use fictional details. Choose whether NextBubble should keep learning. Enable the keyboard and Full Access together in Settings. Return to Maya, tap the message box and switch with the globe. Choose whether to allow automatic AI help.

On the hosted build, sign in with Apple for ongoing help. Try Lucía’s copy exercise. To set up paste, copy `popcorn` in Notes, return and tap **Check paste**. If prompted, allow the read. Then choose **Paste from Other Apps → Allow** in Settings if available. You can finish later.

**What it can do** shows five examples. **Share a screenshot** is optional. Open **Account and plan** to see available help, change sharing, review learning or replay setup.

## Use it in a chat

If iOS asks on every copy, go to **Settings → Apps → NextBubble → Paste from Other Apps → Allow**. On iOS 17, find NextBubble directly in Settings. This gives NextBubble ongoing permission to read copies from other apps. Full Access is separate. If the option is missing, use the Notes check above. It works offline. If a read fails, automatic reads pause until you tap **Paste** or reopen the keyboard.

| What you need | What to do |
| --- | --- |
| Use emoji | Tap the smiley next to **123** to move to the next keyboard, or hold it and choose Emoji. To reach Apple's Emoji keyboard in one tap, open **Settings → General → Keyboard → Keyboards → Edit** and drag Emoji directly below NextBubble. Apple's **ABC** key brings you back. |
| Reply to one bubble | Copy it while NextBubble is open or bring up the keyboard after copying. Tap Paste if you chose tap-only mode. |
| Use several messages | Take a screenshot, tap its preview and choose **Share → NextBubble**. With automatic help on, clear screenshots go straight to the keyboard. Return to the keyboard and review the speakers if asked. Taking a screenshot alone does not hand it to NextBubble. |
| Keep a conversation | In a named screenshot review, turn on **Keep** and tap **Keep and reply**. In the app, use **Save for next time** to choose a name. You can also discard a pending screenshot from its keyboard review. |
| Include earlier context | Choose a saved conversation from the keyboard or add it during screenshot review. A possible match is a suggestion. The keyboard waits for your selection before using its history. |
| Choose a reply | Swipe or use the chevron to browse the three replies without another request. In the expanded panel, choose **Show interest**, **Keep it open**, **Make plans**, **Wrap it up** or enter a custom direction. The choice applies to this request only. Expand to see the full options. Tap one to insert it. |
| Understand another language | Look under the incoming line and the suggested reply for their meanings. Open a clipped suggestion to review it in full. |
| Write your own answer | In automatic mode, pause after typing in your base language in a known other-language chat. Review the proposed wording and tap **Use** to replace the previewed text. |
| Get perspective | Tap the lightbulb or expand and choose **Help me think it through**. This requests another assessment of the same exchange. Explicit requests to end contact may yield guidance without any drafts. |
| Teach it your style | In **My Bubbleprint**, review saved edits and examples or choose a saved conversation to add or remove examples for just that chat. When you use a saved conversation and insert a suggestion into an empty field, edit it and tap **Remember**. Tap **Saved · Undo** to undo that save. |

## What stays on the phone and what gets sent

NextBubble can’t browse your chats. Screenshot text is recognised on your iPhone. AI help sends relevant text through our service to OpenAI. Depending on your settings, this can include copied messages, selected text and paused drafts. You can turn learning off and delete saved edits and examples in **My Bubbleprint**. [Read the privacy notice](https://nextbubble.app/privacy).

**My Bubbleprint** is in development for the hosted beta. In a sponsored practice chat, three eligible replies can give you a first impression, with a quote and a new example to edit. You can try your style on a draft, share an editable card, copy the instructions or restore your own [private backup](docs/bubbleprint.md).

**Learn with OpenAI** is optional. When enabled it keeps a protected history of eligible writing on this iPhone until deleted. Each review can send up to 200 filtered entries, including unsent drafts, both versions of corrections, relevant patterns and forgotten topic identifiers to OpenAI through our service. Each update uses one guidance request. You can view or clear the pending sample, change or remove observations and pause learning.

**Learn from my activity** controls both typing patterns and edits in **My Bubbleprint**. The two sources of learning work differently.

- Starting OpenAI practice shares the scene, practice messages, requested drafts and session style hints. It does not retrieve saved conversations or voice examples. The personal build uses your configured API key. The [private pilot](Service/practice.md) can sponsor a limited introduction using Apple App Attest. It counts attempts per installation, separately from signed-in practice. If sponsorship runs out, continue offline with the draft intact.
- **Edits.** NextBubble stores at most 40 eligible edits of its own suggestions in this profile’s device-only Keychain, including unsent edits. It checks both versions for sensitive content and skips all edit pairs with numbers. In practice, familiar Arabizi spellings such as `7abibi` can count toward your style without saving the line. Other numeric tokens disqualify that line. Live practice still shares the conversation as described above. Filters cannot detect every private detail. Edits expire after 90 days and are pruned on access. Local learning shares style hints. Separate OpenAI learning can share both versions of a correction. A small set of spellings can apply locally after two distinct corrections. Inspect or delete saved edits in **My Bubbleprint**. A signed-in profile receives guest practice from this setup only if you choose **Keep learning** or **Learn with OpenAI**. Existing manually saved examples have their own rules below.
- **Typing.** It counts writing patterns on this device for the current profile, including unsent drafts. Local counters retain no typed words. Active style hints can accompany AI writing requests. The separate automatic help settings below control sending drafts. Pause learning or erase the counters in **My Bubbleprint**. Offline practice habits and signed-in habits are separate.
- Screenshot recognition runs on-device. The shared inbox holds one capture of extracted text, usable once for up to ten minutes. Check the speaker labels before you ask for replies. The image is not sent to the model.
- Settings and saved conversations use device-only Keychain items. Each chat keeps up to 100 messages. Choosing a saved conversation can append a copied message or extend the chat when a reviewed screenshot overlaps reliably. Without a reliable join, combined context is for that request only.
- Remember stores the edited wording with the selected chat. Clearing a draft never counts as a send. Up to 24 examples are kept per chat and the latest eight can be used when you select it. Matching names alone cannot attach these examples. Deleting the conversation deletes its examples. **Privacy and data** can remove unused voice records left by older builds.
- Standard replies use one reasoning request to `gpt-6-luna` with up to 48 selected messages within 24,000 characters, relevant instructions, facts and writing examples. The optional lightbulb sends that context again to `gpt-6.1-terra`. Draft translations use a separate request. A custom planner and writer can still use the two-step path. In a personal build, use **AI connection** to manage the model settings.
- The keyboard detects English, Spanish, French, German, Italian and Portuguese. A limited set of mixed Lebanese Arabizi cues lets the model preserve Latin-script usage and gives you an optional explanation. If a digit-containing message is skipped, check the text yourself before using Paste. Never paste passwords or verification codes.
- Ambiguous messages follow the known chat language or your base language. In automatic mode, new copied messages and a paused draft in a known other-language chat can go to OpenAI. Common link, code and token patterns are filtered, but the filter cannot identify all private text. iOS may ask for paste permission.
- The client requests `store: false`. Provider data handling still applies. Never commit API keys, chat exports, personal examples or generated datasets.

## Who pays for AI

NextBubble covers provider costs for beta, free and paid users. Distributed builds use the hosted service and its limits. The operator’s model key belongs only in the service secret store. Never share it, put it in a build, or ask testers for their own key. Use the [hosted beta export](docs/testflight.md) or [separate purchase rehearsal](docs/revenuecat-sandbox.md). Sales are disabled.

## Set up the development build

1. Open **NextBubble.xcodeproj** in Xcode. To set your development team for the app and both extensions, put `NB_TEAM_NextBubble = YOUR_TEAM_ID` in the ignored file `Config/LocalSigning.xcconfig`. All three targets share a Keychain access group and need the App Group `group.$(TRANSLATE_BUNDLE_BASE)` for protected profile storage on devices. Set `TRANSLATE_BUNDLE_BASE` to a unique identifier if needed. Run the **NextBubble** scheme on an iPhone with iOS 17 or later.
2. Tap **Open Settings → Keyboards**. Enable **NextBubble** and **Allow Full Access** together. Return to Maya and focus the practice field. Hold the globe and choose NextBubble. Opening the keyboard verifies Full Access.
3. To check a copy from another app, type `popcorn` in Notes, copy the word, return and tap **Check paste**. This tap checks the clipboard locally. Choose **Allow Paste** if prompted. For ongoing access, open Settings and choose **Paste from Other Apps → Allow**, then return and confirm **I chose Allow**. You can skip this and keep asking each time.
4. This separate owner-only project can connect directly for local development. Keep the provider key out of signing settings and archives. Never distribute this build.

Optional practice is available for screenshot sharing. Screenshot the practice chat. Tap the preview, choose **Share**, add NextBubble to Favorites, then choose **NextBubble → Finish practice**. The app checks that the practice chat arrived. Pinning is optional and cannot be verified. No Photos permission is needed. The separate **Copy message** sample replaces the clipboard locally for five minutes. It cannot verify permission to read copies from other apps.

## Verification

Run `./scripts/check.sh` on macOS with Xcode installed. The Core, Voice, Typing and Metrics suites use simulated responses and need no API key or chat exports. CI also builds the app and both extensions for the simulator without signing.

[Shipping NextBubble](docs/shipping.md) covers versioning, CI, signed hosted builds, TestFlight, GitHub tags and release drafts, and separate API and website deployments. Start with `python3 scripts/ship.py plan`. See [Fastlane setup](fastlane/README.md) for prerequisites.

To exercise keyboard behavior in a UIKit text field, run `./scripts/check-keyboard.sh <simulator-UDID>` with XcodeGen installed. It builds an isolated test host with a private pasteboard and simulated responses. It leaves keyboard permissions alone. Verify the globe switch and paste permission separately on an iPhone.

See the [code map and manual checks](CONTRIBUTING.md) and [security reporting guide](SECURITY.md). Public builds include no personal voice bank.

## Optional diagnostics and AI evaluations

Sentry crash reports and TelemetryDeck app analytics are separately opt-in and disabled until configured. Promptfoo runs the fictional regression suite. See [integration setup and verification](docs/integrations.md).

## Releases

[GitHub releases](https://github.com/JKalash/nextbubble/releases) · [Build tags](https://github.com/JKalash/nextbubble/tags) · [CI runs](https://github.com/JKalash/nextbubble/actions/workflows/checks.yml) · [Release guide](docs/shipping.md)

Run `python3 scripts/ship.py plan` to see the version, commit and next local build number. Confirm the number in App Store Connect. The [release steps](docs/shipping.md#prepare-a-build) cover signing, checking CI against the exact commit, uploading to TestFlight and tagging the processed build. Use [submit and finish](docs/shipping.md#short-path) for the two steps either side of Apple processing. Public beta releases start as drafts. Purchase QA stays internal.

## Deployments

[Deployment history](https://github.com/JKalash/nextbubble/deployments) · [API deployment guide](docs/shipping.md#deploy-an-api-independently) · [Website publishing](docs/shipping.md#website)

| Destination | Check or prepare |
| --- | --- |
| Free beta API on Render | `python3 scripts/deploy.py status beta` |
| Purchase sandbox on Render | `python3 scripts/deploy.py status qa` |
| [Website](https://nextbubble.app/) on Cloudflare | `python3 scripts/deploy.py site main` prepares a ZIP with the Website Beta link. Add `--pending` to hide it. |

Run `python3 scripts/deploy.py promote qa` or `promote beta` to review the diff and confirm the target. Each API deploy pins a reviewed commit. Publishing the website and uploading an iOS build are separate operations.

## Development

| Task | Start here |
| --- | --- |
| Run local checks | `./scripts/check.sh` · [Testing](docs/testing.md) |
| Update simulator screenshots | [Gallery instructions](CONTRIBUTING.md#screenshot-gallery) |
| Distribute to testers | [Public TestFlight beta](docs/testflight.md) · [Internal purchase testing](docs/revenuecat-sandbox.md) |
| Review the project | [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Integrations](docs/integrations.md) |
