# NextBubble

[![Codecov coverage on main](https://codecov.io/gh/JKalash/nextbubble/branch/main/graph/badge.svg)](https://app.codecov.io/gh/JKalash/nextbubble)

**An iPhone keyboard for texting across languages.** Write what you mean, see how it reads in their language, and edit it before you send. Stuck on a reply? Copy a message or share a screenshot to get ideas that fit the conversation.

[Website](https://nextbubble.app/) · [Join the iPhone beta](https://nextbubble.app/#join) · [Interactive tour](https://nextbubble.app/screens) · [Privacy and help](https://nextbubble.app/privacy)

<p align="center">
  <a href="https://nextbubble.app/screens"><img width="32%" src="marketing/app-store/export/en/iphone-6.9/01.png" alt="Translate your own text into casual Spanish"></a>
  <a href="https://nextbubble.app/screens"><img width="32%" src="marketing/app-store/export/en/iphone-6.9/02.png" alt="Understand an incoming Spanish message in English"></a>
  <a href="https://nextbubble.app/screens"><img width="32%" src="marketing/app-store/export/en/iphone-6.9/03.png" alt="Choose how to answer a tricky invitation"></a>
</p>

## Try it on iPhone

Check [TestFlight availability](https://nextbubble.app/#join) or [try the demo](https://nextbubble.app/screens) in your browser. The demo uses fictional chats. The public beta is free and includes AI access.

In the app, practise a conversation, then turn on **NextBubble** and **Allow Full Access** in iPhone Settings. Hold the globe in a chat to switch keyboards.

- **Writing your own message?** Type in your language and review the translation before replacing your draft.
- **Need more context?** Share a screenshot with NextBubble. Check who said what and leave out anything private.
- **Unsure how to answer?** Compare reply ideas or ask for a second opinion. You choose what goes into the text field and when to send it.

## Privacy and control

NextBubble can’t browse your chats. Screenshot text is recognised on your iPhone. AI help sends relevant text through our service to OpenAI. Depending on your settings, this can include copied messages, selected text and paused drafts. You can turn learning off and delete saved edits and examples in **How you text**. [Read the privacy notice](https://nextbubble.app/privacy).

## Releases

[GitHub releases](https://github.com/JKalash/nextbubble/releases) · [Build tags](https://github.com/JKalash/nextbubble/tags) · [CI runs](https://github.com/JKalash/nextbubble/actions/workflows/checks.yml) · [Release guide](docs/shipping.md)

Run `python3 scripts/ship.py plan` to see the version, commit and next local build number. Confirm the number in App Store Connect. The [release steps](docs/shipping.md#prepare-a-build) cover signing, checking CI against the exact commit, uploading to TestFlight and tagging the processed build. Use [submit and finish](docs/shipping.md#short-path) for the two steps either side of Apple processing. Public beta releases start as drafts. Purchase QA stays internal.

## Deployments

[Deployment history](https://github.com/JKalash/nextbubble/deployments) · [API deployment guide](docs/shipping.md#deploy-an-api-independently) · [Website publishing](docs/shipping.md#website)

| Destination | Check or prepare |
| --- | --- |
| Free beta API on Render | `python3 scripts/deploy.py status beta` |
| Purchase sandbox on Render | `python3 scripts/deploy.py status qa` |
| [Website](https://nextbubble.app/) on Cloudflare | `python3 scripts/deploy.py site codex/website-beta-invites` prepares a ZIP with enrollment closed. See the website guide before opening TestFlight enrollment. |

Run `python3 scripts/deploy.py promote qa` or `promote beta` to review the diff and confirm the target. Each API deploy pins a reviewed commit. Publishing the website and uploading an iOS build are separate operations.

## Development

Open `NextBubble.xcodeproj` in Xcode and run the **NextBubble** scheme on iOS 17 or later. For device signing, set `NB_TEAM_NextBubble` in the ignored `Config/LocalSigning.xcconfig`. The app and both extensions share a Keychain access group. Keep personal development builds private.

| Task | Start here |
| --- | --- |
| Run local checks | `./scripts/check.sh` · [Testing](docs/testing.md) |
| Update simulator screenshots | [Gallery instructions](CONTRIBUTING.md#screenshot-gallery) |
| Distribute to testers | [Public TestFlight beta](docs/testflight.md) · [Internal purchase testing](docs/revenuecat-sandbox.md) |
| Review the project | [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Integrations](docs/integrations.md) |
