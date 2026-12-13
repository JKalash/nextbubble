# NextBubble · Quiet companion

## Native V2

The HTML boards in this directory are the earlier V1 work. The native app follows the later **Version 2** phone in the [private Claude Design project](https://claude.ai/artifact/1DLbicCijutRV3pt2oaLeN). Keep the canvas testing controls outside the app.

Start in `App/FirstRun.swift`. Maya takes three replies before offering learning. The keyboard and Full Access share one Settings visit. The next Maya field checks the keyboard, then asks about AI help. Sign-in comes before Lucía’s copy lesson. A tagged sample alone never verifies cross-app paste.

Home lives in `App/CompanionHome.swift`. Check one repair card at a time, then the five demos and the separate screenshot guide in `App/Discovery.swift`. Plan and Apple sign-in require the hosted build.

Run `FIRST_RUN_ONLY=1 bash scripts/check-companion.sh <simulator-udid>` for the first-run fixtures. Run `GUIDED_SETUP=1 bash scripts/check-installed-keyboard.sh` separately to exercise the packaged extensions on a new simulator. The fixture suite cannot prove that iOS granted Full Access or paste permission.

## Archived V1 boards

This is an edit of the exported Claude Design project. The working boards are Main, Plan, System and Handoff. They use the original DC runtime and canvas. The Before board, older drafts and uploads are unchanged.

Open `Main.dc.html` in the assembled folder. The chat is fictional. Typing, choosing a reply, swiping, correcting a speaker and undoing a draft work in the browser. The translations are scripted for sample lines. The preview has no AI, sign-in or purchase connection. It loads Instrument Sans and Fraunces from Google Fonts when online.

## Three openings

- **Lucía** — Copy the message, try “maybe saturday instead?” and check the meaning. Compare **Use Spanish**, **Undo** and **Keep mine**. Free writing stays available even when a sample translation is unavailable.
- **Sam** — Copy “yeah 😅”, share the example screenshot, check the question about Jake and exclude the private line. Use the screenshot alone or choose a saved context.
- **Dani** — Choose a direction and browse three alternatives by swiping or tapping **Next**. Insert one, edit it and use the arrow to send only in the example. There is one optional follow-up.

For the returning experience, tap **Set up ✓** and **+1 week** under the phone. Try **Dark**, **No access** and **Limit**. Use **App** to simulate switching apps. Return with the matching contact button. **Account & plan** collects the allowance, restore, subscription management and account deletion. Prices, eligibility and renewals are examples. No sale can occur.

## Open the interactive prototype

Unzip `Quiet-companion-revised.zip` and open `Quiet companion/Main.dc.html` in a browser. Keep the adjacent runtime and assets together. The original Claude Design export is no longer needed in the repository.

To preview later revisions, copy the tracked boards and canvas into a fresh copy of the extracted project. From the repository root, with the ZIP in Downloads, run

```sh
output="$(mktemp -d)"
unzip -q "$HOME/Downloads/Quiet-companion-revised.zip" -d "$output"
cp docs/quiet-companion/*.dc.html docs/quiet-companion/canvas.json docs/quiet-companion/README.md "$output/Quiet companion/"
open "$output/Quiet companion/Main.dc.html"
```
