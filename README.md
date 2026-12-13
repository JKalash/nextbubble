<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/Icon.png" width="104" alt="NextBubble icon">
</p>
<h1 align="center">NextBubble</h1>
<p align="center"><strong>Understand the conversation and find the words to reply in your own voice.</strong></p>
<p align="center">
  <img alt="iOS 17+" src="https://img.shields.io/badge/iOS-17%2B-34766A">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138">
  <a href="https://github.com/JKalash/nextbubble/actions/workflows/checks.yml"><img alt="Swift checks" src="https://github.com/JKalash/nextbubble/actions/workflows/checks.yml/badge.svg"></a>
</p>
<p align="center"><a href="#try-it-first">Offline demo</a> · <a href="#set-up-the-development-build">Build</a> · <a href="#what-stays-on-the-phone-and-what-gets-sent">Privacy</a> · <a href="CONTRIBUTING.md">Contribute</a></p>

NextBubble helps you decide what to say back. Copy one message or share a conversation. Swipe between different ways to respond, see what a reply means in your language and tap to edit it. You decide whether to send it.

## What the app looks like

[**Take the interactive tour →**](https://jkalash.github.io/nextbubble/) · [Browse all screens](https://jkalash.github.io/nextbubble/#gallery)

<p align="center">
  <a href="https://jkalash.github.io/nextbubble/#MatchResult"><img width="29%" src="showcase/screens/MatchResult.webp" alt="Mira suggests coffee at three. The keyboard remembers you finish at five."></a>
  &nbsp;
  <a href="https://jkalash.github.io/nextbubble/#SpanishPanel"><img width="29%" src="showcase/screens/SpanishPanel.webp" alt="Spanish reply options with their English meanings"></a>
  &nbsp;
  <a href="https://jkalash.github.io/nextbubble/#ShareOmission"><img width="29%" src="showcase/screens/ShareOmission.webp" alt="Leave a private appointment out of a shared conversation"></a>
</p>

The tour uses fictional conversations and simulated replies. [GitHub Actions](https://github.com/JKalash/nextbubble/actions/workflows/gallery.yml) refreshes the hosted gallery on Mondays. [How to update screenshots](CONTRIBUTING.md#screenshot-gallery)

## Try it first

On Welcome, choose a conversation. Try a Spanish draft with Lucía, give Sam’s “yeah 😅” context, or work out how to say no to Dani. These three previews use fictional text on this iPhone. The arrow simulates sending. Try a second turn or switch to practice for a conversation you steer.

Choose **Start my own chat** to create a fictional conversation. Choose a scene or write your own, then pick the language. **Start with OpenAI** lets the other person open. Write up to three replies. Ask for ideas, translate a draft or polish it as needed. After three turns, compare two versions of a new message in your own language. You can pick either and still rewrite it, or choose **Neither**. Identical versions and failed comparisons leave your own writing visible. **Practice my wording offline** lets you write both sides without a generative model. The same exercise is in **What it knows**.

Choose **Show me how it works** for five hands-on lessons. They use fictional conversations and a simulated keyboard. The tour works offline without an account, access to the clipboard or an API key.

1. Copy Noor’s question, browse three scripted replies and send one. Your choice stays in the demo. After setup, **What it knows** lets you write your own example and explicitly save it.
2. Guess what Marta needs. Read the English meaning and insert just the Spanish.
3. Write your own message in English, preview the Spanish and try Undo.
4. Give Sam’s “yeah 😅” some context by sharing a screenshot and fixing a speaker label.
5. Check your read of Alex’s reply against a second opinion.

Choose **Set up now** or **Just look around first**. Home offers **Finish setup** until the checks pass.

- **What it knows** shows your edits, saved conversations, examples and temporary screenshot. The most recent messages on the wording list stay hidden until you ask. **Delete my examples** removes the writing samples you added for every chat. It leaves per-person wording and automatic learning alone.
- **What it does** controls automatic help and learning. Open **Privacy and data** here for local counts and optional sharing.
- **What it needs** checks the keyboard, Full Access and paste. The personal build also has **AI connection** here.
- **How do I…?** opens individual examples or **Replay the tour**. **Find something** searches for controls without searching your conversations.
- **Account & plan** in the hosted app shows the service allowance, live sharing permission and account actions. Payment controls depend on the build. Sales remain disabled.

## Set up the development build

1. Open **NextBubble.xcodeproj** in Xcode. To set your development team for the app and both extensions, put `NB_TEAM_NextBubble = YOUR_TEAM_ID` in the ignored file `Config/LocalSigning.xcconfig`. All three targets share a Keychain access group. Set `TRANSLATE_BUNDLE_BASE` to a unique identifier if needed. Run the **NextBubble** scheme on an iPhone with iOS 17 or later.
2. Tap **Open Settings → Keyboards**. Enable **NextBubble** and **Allow Full Access** together. Return to the app, tap **Try the keyboard** and focus the practice field. Hold the globe and choose NextBubble. Opening the keyboard verifies Full Access.
3. To check a copy from another app, type `popcorn` in Notes, copy the word, return and tap **Check paste**. This tap checks the clipboard locally. Choose **Allow Paste** if prompted. For ongoing access, open Settings and choose **Paste from Other Apps → Allow**, then return and confirm **I chose Allow**. You can skip this and keep asking each time.
4. Pick **When I copy** or **Only when I tap**. Change this in **What it does**. Add your OpenAI API key for live replies in the development build, or keep practising offline. The separate [hosted build](Deployment/README.md) uses Sign in with Apple and explicit consent. Configure the sign-in screen’s daily allowance copy with the `NEXTBUBBLE_DAILY_ALLOWANCE` build setting. Its private EU staging template keeps purchases off. See the [release review](docs/release-readiness.md) for what has been tested and what remains blocked.

Optional practice is available for screenshot sharing. Screenshot the practice chat. Tap the preview, choose **Share**, add NextBubble to Favorites, then choose **NextBubble → Finish practice**. The app checks that the practice chat arrived. Pinning is optional and cannot be verified. No Photos permission is needed. The separate **Copy message** sample replaces the clipboard locally for five minutes. It cannot verify permission to read copies from other apps.

## Use it in a chat

If iOS asks on every copy, go to **Settings → Apps → NextBubble → Paste from Other Apps → Allow**. On iOS 17, find NextBubble directly in Settings. This gives NextBubble ongoing permission to read copies from other apps. Full Access is separate. If the option is missing, use the Notes check above. It works offline. If a read fails, automatic reads pause until you tap **Paste** or reopen the keyboard.

| What you need | What to do |
| --- | --- |
| Reply to one bubble | Copy it while NextBubble is open or bring up the keyboard after copying. Tap Paste if you chose tap-only mode. |
| Use several messages | Take a screenshot, tap its preview and choose **Share → NextBubble**. Confirm **Use in keyboard**. Return to the keyboard and review the speakers if asked. Automatic replies from clear shared screens have a separate opt-in in **What it does**. Taking a screenshot alone does not hand it to NextBubble. |
| Keep a conversation | In a named screenshot review, turn on **Keep** and tap **Keep and reply**. In the app, use **Save for next time** to choose a name. You can also discard a pending screenshot from its keyboard review. |
| Include earlier context | Choose a saved conversation from the keyboard or add it during screenshot review. A possible match is a suggestion. The keyboard waits for your selection before using its history. |
| Choose a reply | Swipe or use the chevron to browse the three replies without another request. In the expanded panel, choose **Show interest**, **Keep it open**, **Make plans**, **Wrap it up** or enter a custom direction. The choice applies to this request only. Expand to see the full options. Tap one to insert it. |
| Understand another language | Look under the incoming line and the suggested reply for their meanings. Open a clipped suggestion to review it in full. |
| Write your own answer | In automatic mode, pause after typing in your base language in a known other-language chat. Review the proposed wording and tap **Use** to replace the previewed text. |
| Get perspective | Tap the lightbulb or expand and choose **Help me think it through**. This requests another assessment of the same exchange. Explicit requests to end contact may yield guidance without any drafts. |
| Teach it your style | In **What it knows**, add general examples or choose a saved conversation to add or remove examples for just that chat. When you use a saved conversation and insert a suggestion into an empty field, edit it and tap **Remember**. Tap **Saved · Undo** to undo that save. |

## What stays on the phone and what gets sent

- Starting OpenAI practice shares the scene, practice messages, requested drafts and session style hints. It does not retrieve saved conversations or voice examples. The personal build uses your configured API key. The [private pilot](Service/practice.md) can sponsor a limited introduction using Apple App Attest. It counts attempts per installation, separately from signed-in practice. The app shows which allowance applies before starting. If sponsorship runs out, continue offline with the draft intact.
- **Learn from my edits** is a separate opt-in. NextBubble stores at most 40 eligible edits of its own suggestions in this profile’s device-only Keychain, including unsent edits. It checks both versions for sensitive content and skips all edit pairs with numbers. In practice, familiar Arabizi spellings such as `7abibi` can count toward your style without saving the line. Other numeric tokens disqualify that line. Live practice still shares the conversation as described above. Filters cannot detect every private detail. Edits expire after 90 days and are pruned on access. The automatic archive sends only style labels for replies and Polish. A small set of spellings can apply locally after two distinct corrections. Pause in **What it does**. Inspect and delete in **What it knows**. A signed-in profile receives guest practice from this setup only if you choose **Keep my voice**. Existing manually saved examples have their own rules below.
- **Learn from my typing** is optional. It counts writing patterns on this device for the current profile, including unsent drafts. It does not archive typed words. Active style hints can accompany AI writing requests. The separate automatic help settings below control sending drafts. Pause in **What it does** or erase the counters in **What it knows**. Offline practice habits and signed-in habits are separate.
- Screenshot recognition runs on-device. The shared inbox holds one capture of extracted text, usable once for up to ten minutes. Check the speaker labels before you ask for replies. The image is not sent to the model.
- Settings and saved conversations use device-only Keychain items. Each chat keeps up to 100 messages. Choosing a saved conversation can append a copied message or extend the chat when a reviewed screenshot overlaps reliably. Without a reliable join, combined context is for that request only.
- Remember stores the edited wording with the selected chat. Clearing a draft never counts as a send. Up to 24 examples are kept per chat and the latest eight can be used when you select it. Matching names alone cannot attach these examples. Deleting the conversation deletes its examples. **Privacy and data** can remove unused voice records left by older builds.
- Standard replies use one reasoning request to `gpt-6-luna` with up to 48 selected messages within 24,000 characters, relevant instructions, facts and writing examples. The optional lightbulb sends that context again to `gpt-6.1-terra`. Translations stream separately with reasoning off. A custom planner and writer can still use the two-step path. **What it needs → AI connection → Use recommended models** restores the standard pair when saved.
- The keyboard detects English, Spanish, French, German, Italian and Portuguese. A limited set of mixed Lebanese Arabizi cues lets the model preserve Latin-script usage and gives you an optional explanation. If a digit-containing message is skipped, check the text yourself before using Paste. Never paste passwords or verification codes.
- Ambiguous messages follow the known chat language or your base language. In automatic mode, new copied messages and a paused draft in a known other-language chat can go to OpenAI. Common link, code and token patterns are filtered, but the filter cannot identify all private text. iOS may ask for paste permission.
- The client requests `store: false`. Provider data handling still applies. Never commit API keys, chat exports, personal examples or generated datasets.

## Verification

Run `./scripts/check.sh` on macOS with Xcode installed. The Core, Voice, Typing and Metrics suites use simulated responses and need no API key or chat exports. CI also builds the app and both extensions for the simulator without signing.

[Fastlane setup and commands](fastlane/README.md) cover the Swift checks, simulator build, and personal-app TestFlight archive and upload.

To exercise keyboard behavior in a UIKit text field, run \`./scripts/check-keyboard.sh <simulator-UDID>\` with XcodeGen installed. It builds an isolated test host with a private pasteboard and simulated responses. It leaves keyboard permissions alone. Verify the globe switch and paste permission separately on an iPhone.

See the [code map and manual checks](CONTRIBUTING.md) and [security reporting guide](SECURITY.md). Public builds include no personal voice bank.

## Optional diagnostics and AI evaluations

Sentry crash reports and TelemetryDeck app analytics are separately opt-in and disabled until configured. Promptfoo runs the fictional regression suite. See [integration setup and verification](docs/integrations.md).
