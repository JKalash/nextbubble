# NextBubble · Quiet companion

This is an edit of the exported Claude Design project. The working boards are Main, Plan, System and Handoff. They use the original DC runtime and canvas. The Before board, older drafts and uploads are unchanged.

Open `Main.dc.html` in the assembled folder. The chat is fictional. Typing, choosing a reply, swiping, correcting a speaker and undoing a draft work in the browser. The translations are scripted for sample lines. The preview has no AI, sign-in or purchase connection. It loads Instrument Sans and Fraunces from Google Fonts when online.

## Three openings

- **Lucía** — Copy the message, try “maybe saturday instead?” and check the meaning. Compare **Use Spanish**, **Undo** and **Keep mine**. Free writing stays available even when a sample translation is unavailable.
- **Sam** — Copy “yeah 😅”, share the example screenshot, check the question about Jake and exclude the private line. Use the screenshot alone or choose a saved context.
- **Dani** — Choose a direction and browse three alternatives by swiping or tapping **Next**. Insert one, edit it and use the arrow to send only in the example. There is one optional follow-up.

For the returning experience, tap **Set up ✓** and **+1 week** under the phone. Try **Dark**, **No access** and **Limit**. Use **App** to simulate switching apps. Return with the matching contact button. **Account & plan** collects the allowance, restore, subscription management and account deletion. Prices, eligibility and renewals are examples. No sale can occur.

## Reassemble from the repository

The repository tracks the changed boards and canvas. The original exporter supplies the runtime, earlier drafts and assets. From the repository root, use a fresh destination to preserve the original.

```sh
original="NextBubble · Quiet companion (redesign)-project"
output="$(mktemp -d)/Quiet companion"
cp -R "$original" "$output"
cp docs/quiet-companion/*.dc.html docs/quiet-companion/canvas.json docs/quiet-companion/README.md "$output/"
open "$output/Main.dc.html"
```
