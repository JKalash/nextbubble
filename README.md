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

On first launch, try three fictional conversations. They use the keyboard’s real typing and suggestion controls with offline examples. No account, paste permission or API key is required.

- **Plans** — Sam suggests coffee at 3. Tap **Try 5 pm** to see how an earlier constraint changes the options.
- **In Spanish** — Read the invitation and each suggested reply in English. Tap a suggestion to insert only the Spanish.
- **Mixed signals** — Tap **Help me think it through** for a second opinion. Return to the keys to edit a reply.

You can replay the sample from Home. **Capture a conversation** is also on Home, with a sample screenshot review, a photo picker and instructions for sharing a screenshot from a chat.

## Set up the development build

1. Open **NextBubble.xcodeproj** in Xcode. Select your development team for **NextBubble**, **NextBubbleKeyboard** and **NextBubbleCaptureShare**. They share a Keychain access group. Set `TRANSLATE_BUNDLE_BASE` to a unique identifier if needed. Run the **NextBubble** scheme on an iPhone with iOS 17 or later.
2. In the app, choose when to suggest. **When I copy** enables automatic suggestions for new copies and previews of drafts in other languages. **Only when I tap** waits for an explicit request. You can change this immediately in Settings.
3. In iOS Settings, go to **General → Keyboard → Keyboards → Add New Keyboard**. Choose **NextBubble**, then turn on **Allow Full Access** for it. Ordinary typing works without Full Access.
4. For live suggestions in this development build, add an OpenAI API key in **Settings → AI connection**. The separate [hosted build](Deployment/README.md) uses Sign in with Apple and daily allowances. Its private EU staging template keeps purchases off. See the [release review](docs/release-readiness.md) for what has been tested and what remains blocked.
5. On Home, tap **Try the keyboard** after choosing when to suggest. Pick English or Spanish, copy the sample and switch to NextBubble with the globe key. In tap-only mode, use **Paste**. Try the lightbulb, swipe for another option, insert one and undo it. These two examples have prewritten replies and work without an API key. The app records successful keyboard and automatic sample paste checks locally. The sample copy stays on this device and expires after five minutes.

## Use it in a chat

| What you need | What to do |
| --- | --- |
| Reply to one bubble | Copy it while NextBubble is open or bring up the keyboard after copying. Tap Paste if you chose tap-only mode. |
| Use several messages | Take a screenshot, tap its preview and choose **Share → NextBubble**. Confirm **Use in keyboard**. Return to the keyboard and review the speakers if asked. Automatic replies from clear shared screens have a separate opt-in in Settings. Taking a screenshot alone does not hand it to NextBubble. |
| Keep a conversation | In a named screenshot review, turn on **Keep** and tap **Keep and reply**. In the app, use **Save for next time** to choose a name. You can also discard a pending screenshot from its keyboard review. |
| Include earlier context | Choose a saved conversation from the keyboard or add it during screenshot review. A possible match is a suggestion. The keyboard waits for your selection before using its history. |
| Choose a reply | Swipe or use the chevron to browse the three replies without another request. In the expanded panel, choose **Tell it what you want to say** to request new options with a one-off instruction. Expand to see the full options. Tap one to insert it. |
| Understand another language | Look under the incoming line and the suggested reply for their meanings. Open a clipped suggestion to review it in full. |
| Write your own answer | In automatic mode, pause after typing in your base language in a known other-language chat. Review the proposed wording and tap **Use** to replace the previewed text. |
| Get perspective | Tap the lightbulb or expand and choose **Help me think it through**. This requests another assessment of the same exchange. Explicit requests to end contact may yield guidance without any drafts. |
| Teach it your style | In **Your voice**, add general examples or choose a saved conversation to add or remove examples for just that chat. When you use a saved conversation and insert a suggestion into an empty field, edit it and tap **Remember**. Tap **Saved · Undo** to undo that save. |

For Back Tap on iOS 18 or later, create a shortcut with **Take Screenshot** followed by **Capture Chat Screenshot**. Use the screenshot as the second action’s input, then choose the shortcut in **Settings → Accessibility → Touch → Back Tap**. The app can show a ready-made shortcut link when the app target has a published iCloud URL in `NEXTBUBBLE_CAPTURE_SHORTCUT_URL`. This repo does not supply a published link.

## What stays on the phone and what gets sent

- Screenshot recognition runs on-device. The shared inbox holds one capture of extracted text, usable once for up to ten minutes. Check the speaker labels before you ask for replies. The image is not sent to the model.
- Settings and saved conversations use device-only Keychain items. Each chat keeps up to 100 messages. Choosing a saved conversation can append a copied message or extend the chat when a reviewed screenshot overlaps reliably. Without a reliable join, combined context is for that request only.
- Remember stores the edited wording with the selected chat. Clearing a draft never counts as a send. Up to 24 examples are kept per chat and the latest eight can be used when you select it. Matching names alone cannot attach these examples. Deleting the conversation deletes its examples. **Privacy and data** can remove unused voice records left by older builds.
- Standard replies use one reasoning request to `gpt-6-luna` with up to 48 selected messages within 24,000 characters, relevant instructions, facts and writing examples. The optional lightbulb sends that context again to `gpt-6.1-terra`. Translations stream separately with reasoning off. A custom planner and writer can still use the two-step path. **Settings → AI connection → Use recommended models** restores the standard pair when saved.
- The keyboard detects English, Spanish, French, German, Italian and Portuguese. A limited set of mixed Lebanese Arabizi cues lets the model preserve Latin-script usage and gives you an optional explanation. If a digit-containing message is skipped, check the text yourself before using Paste. Never paste passwords or verification codes.
- Ambiguous messages follow the known chat language or your base language. In automatic mode, new copied messages and a paused draft in a known other-language chat can go to OpenAI. Common link, code and token patterns are filtered, but the filter cannot identify all private text. iOS may ask for paste permission.
- The client requests `store: false`. Provider data handling still applies. Never commit API keys, chat exports, personal examples or generated datasets.

## Verification

Run `./scripts/check.sh` on macOS with Xcode installed. The Core, Voice, Typing and Metrics suites use simulated responses and need no API key or chat exports. CI also builds the app and both extensions for the simulator without signing.

To exercise keyboard behavior in a UIKit text field, run \`./scripts/check-keyboard.sh <simulator-UDID>\` with XcodeGen installed. It builds an isolated test host with a private pasteboard and simulated responses. It leaves keyboard permissions alone. Verify the globe switch and paste permission separately on an iPhone.

See the [code map and manual checks](CONTRIBUTING.md) and [security reporting guide](SECURITY.md). Public builds include no personal voice bank.
