<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/Icon.png" width="104" alt="NextBubble icon">
</p>
<h1 align="center">NextBubble</h1>
<p align="center"><strong>An iOS keyboard for writing replies in your own voice.</strong></p>
<p align="center">
  <img alt="iOS 17+" src="https://img.shields.io/badge/iOS-17%2B-34766A">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI-F05138">
  <a href="https://github.com/JKalash/nextbubble/actions/workflows/checks.yml"><img alt="Swift checks" src="https://github.com/JKalash/nextbubble/actions/workflows/checks.yml/badge.svg"></a>
</p>
<p align="center"><a href="#try-it-first">Offline demo</a> · <a href="#set-up-the-development-build">Build</a> · <a href="#what-stays-on-the-phone-and-what-gets-sent">Privacy</a> · <a href="CONTRIBUTING.md">Contribute</a></p>

NextBubble helps you write your next message. Give the keyboard one message or a conversation, browse three suggestions, then tap one to edit it in the chat app. You always send it yourself.

## Try it first

On first launch, Sam asks about coffee at 3. Tap **Try 5 pm** to change your earlier message. The reply changes because the time no longer works. Swipe for another option, insert one, edit it and try sending it inside the sample chat. The demo uses local examples and the keyboard’s real controls. It needs no account, clipboard access, API key or network connection.

You can replay the sample from Home. **Capture a conversation** is also on Home, with a sample screenshot review, a photo picker and instructions for sharing a screenshot from a chat.

## Set up the development build

1. Open **NextBubble.xcodeproj** in Xcode. Select your development team for **NextBubble**, **NextBubbleKeyboard** and **NextBubbleCaptureShare**. They share a Keychain access group. Set `TRANSLATE_BUNDLE_BASE` to a unique identifier if needed. Run the **NextBubble** scheme on an iPhone with iOS 17 or later.
2. In the app, choose when to suggest. **When I copy** enables automatic suggestions for new copies and previews of drafts in other languages. **Only when I tap** waits for an explicit request. You can change this immediately in Settings.
3. In iOS Settings, go to **General → Keyboard → Keyboards → Add New Keyboard**. Choose **NextBubble**, then turn on **Allow Full Access** for it. Ordinary typing works without Full Access.
4. For live suggestions in this development build, add an OpenAI API key in **Settings → AI connection**. Hosted sign-in, allowances and subscriptions are still future work.
5. In keyboard practice, copy the sample message and switch to NextBubble with the globe key. In tap-only mode, use Paste. The app records successful keyboard and sample paste checks locally.

## Use it in a chat

| What you need | What to do |
| --- | --- |
| Reply to one bubble | Copy it while NextBubble is open or bring up the keyboard after copying. Tap Paste if you chose tap-only mode. |
| Use several messages | Take a screenshot, tap its preview and choose **Share → NextBubble**. Return to the keyboard, tap **Review screenshot**, correct the speakers or exclude lines, then request replies. Taking a screenshot alone does not hand it to NextBubble. |
| Keep a conversation | In a named screenshot review, turn on **Keep** and tap **Keep and reply**. In the app, use **Save for next time** to choose a name. You can also discard a pending screenshot from its keyboard review. |
| Include earlier context | Choose a saved conversation from the keyboard or add it during screenshot review. A possible match is a suggestion. The keyboard waits for your selection before using its history. |
| Choose a reply | Swipe or use the chevron to browse the three replies without another request. Expand to see the full options. Tap one to insert it. |
| Teach it your style | In **Your voice**, add general examples or choose a saved conversation to add or remove examples for just that chat. When you use a saved conversation and insert a suggestion into an empty field, edit it and tap **Remember**. Tap **Saved · Undo** to undo that save. |

For Back Tap on iOS 18 or later, create a shortcut with **Take Screenshot** followed by **Capture Chat Screenshot**. Use the screenshot as the second action’s input, then choose the shortcut in **Settings → Accessibility → Touch → Back Tap**. The app can show a ready-made shortcut link when the app target has a published iCloud URL in `NEXTBUBBLE_CAPTURE_SHORTCUT_URL`. This repo does not supply a published link.

## What stays on the phone and what gets sent

- Screenshot recognition runs on-device. The shared inbox holds one capture of extracted text, usable once for up to ten minutes. Check the speaker labels before you ask for replies. The image is not sent to the model.
- Settings and saved conversations use device-only Keychain items. Each chat keeps up to 100 messages. Choosing a saved conversation can append a copied message or extend the chat when a reviewed screenshot overlaps reliably. Without a reliable join, combined context is for that request only.
- Remember stores the edited wording with the selected chat. Clearing a draft never counts as a send. Up to 24 examples are kept per chat and the latest eight can be used when you select it. Matching names alone cannot attach these examples. Deleting the conversation deletes its examples. **Privacy and data** can remove unused voice records left by older builds.
- By default a planner (`gpt-5.4`) gets up to 48 selected messages within 24,000 characters, relevant instructions and facts. A writer (`gpt-5.4-mini`) gets the brief, up to four recent messages and applicable style examples. A saved quick-mode preference uses a single request instead. The development connection lets you change model IDs.
- The keyboard detects English, Spanish, French, German, Italian and Portuguese. Ambiguous messages follow the known chat language or your base language. In automatic mode, new copied messages and a paused draft in a known other-language chat can go to OpenAI. Common link, code and token patterns are filtered, but the filter cannot identify all private text. iOS may ask for paste permission.
- The client requests `store: false`. Provider data handling still applies. Never commit API keys, chat exports, personal examples or generated datasets.

## Verification

Run `./scripts/check.sh` on macOS with Xcode installed. The Core and Voice suites use simulated responses and need no API key or chat exports. CI also builds the app and both extensions for the simulator without signing.

See the [code map and manual checks](CONTRIBUTING.md) and [security reporting guide](SECURITY.md). Public builds include no personal voice bank.
