# App Store screenshots · capture checklist (for Codex)

The gallery in `export/` is rendered by `layout.js` from the app's real states (the
`showcase/screens` captures and the strings in `Keyboard/`, `Shared/` and the `.lproj`
files). It is not a photo of the running app. Before the next store update, capture each
state below from the app itself and compare it with the export. If anything differs,
fix the rendered version (`copy.js`) or the app so they match. Never fix the
screenshot so it shows something the app doesn't do.

## Setup, every capture

- Simulators: **iPhone 17 Pro Max** (6.9″, 1320 × 2868) and **iPad Pro 13″ (M4)** (2064 × 2752). Light mode.
- Status bar: `xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3`
- Host chat: the test host must not show “SIMULATOR · OFFLINE” or any test label. Add a screenshot mode to the harness that hides it, or use Messages with fictional contacts only.
- Replies, meanings and readings must come from **offline fixtures** that hold the exact strings in `copy.js`. Live model output varies, and the store needs these words.
- Fictional names only: Lucía, Jamie, Nerea, Sam, Alex, Carla, Dani (English set); Jake, Marta, Emma, Sergio, Alex, Tom, Priya (Spanish set).
- Keyboard: NextBubble with Full Access on and automatic suggestions on.

## The seven states

| # | State in the app | English set | Spanish set | Check |
|---|---|---|---|---|
| 1 | **DraftAutomatic**: type in the field; the translation preview sits above the keys with **Use** and ×. | Chat language Spanish. Draft “only if you’re buying the first round 😏” → “solo si la primera ronda la pagas tú 😏” | Chat language English, primary Spanish. Draft “solo si la primera ronda la pagas tú 😏” → “only if you’re buying the first round 😏” | The preview must show **Use**, not **Review**. If the line wraps and the app switches to Review, shorten the draft in `copy.js`. |
| 2 | **Conversation panel** with three reply ideas, same language. “Insert for Jamie” needs Jamie as a saved chat. | Labels HONEST / ALL IN / BOW OUT, replies as in `copy.js` | SINCERIDAD / ME APUNTO / MEJOR OTRO DÍA | Style labels are model output: the fixture must return them exactly. No meaning lines and no language button (same language). |
| 3 | **Meaning strip**: copy only part of a message. Copied text and meaning above the keys, first idea “1/3” below. | Copy “no te rayes 😘” → “don’t stress 😘” | Copy “don’t sweat it 😘” → “no te agobies 😘” | The phrase copied and the meaning shown must match the highlighted phrase exactly. The highlight in the chat bubble is a marketing emphasis, not app UI. |
| 4 | **Check who said what** after Share → NextBubble on a chat screenshot. | Sam: hike sunday then? / should i invite jake? / yeah 😅 | Sergio: ¿ruta el domingo? / ¿le digo a Jaime que venga? / vale 😅 | Tags Me/Them (Yo/Otra persona), “Reply to …”, **Suggest reply**. The keyboard never reads the chat by itself: the person shares the screenshot. |
| 5 | **Help me think it through** result: read (eye) + next move (arrow) in the tinted box, goal chips, reply ideas. | Alex: “haha maybe! work is insane rn” | Same English chat; read, next move and meanings in Spanish, replies in English with the **ES** button | The read must separate what was said from what one message can’t tell you. |
| 6 | Companion › **How you text** (`App/CompanionStyle.swift`), learning on, 64 messages. | “How you text · From 64 messages”: lowercase / no full stops / short / abbreviations, Learn from my activity on | “Cómo escribes · De 64 mensajes”: minúsculas / sin punto final / breve / abreviaturas, Aprender de mi actividad on | Verified in the simulator by Codex in both languages (2026-12-11). Shows the toggle and Forget all of it, so “Optional. See what it learned, or erase it.” stays true. |
| 7 | **ReplyAdded**: a reply inserted into the message box; Undo, Polish and Translate above the keys. | Group “Piso”: Carla / Dani, inserted “culpable 🙋 mañana te compro dos” | Group “Flat 4B”: Tom / Priya, inserted “guilty 🙋 i’ll buy you two tomorrow” | The message is in the box, not sent. |

## Gaps found while building the gallery

1. **iPad.** The iPad set shows the product at Display Zoom size so it reads in a 2064 px frame. Capture the iPad states with Display Zoom set to Larger Text, or accept that a native-scale capture looks smaller than the export.
2. **Slide 1 length.** Confirm the draft preview keeps the one-tap **Use** button for this sentence (`KeyboardSurface.draftStrip` switches to Review when the text doesn’t fit).

## Export rules (already applied)

PNG, RGB with no alpha. 1320 × 2868 (iPhone 6.9″), 1206 × 2622 (iPhone 6.3″, the size App Store Connect asked for), 1284 × 2778 (iPhone 6.5″), 2064 × 2752 (iPad 13″). No prices, trials, ratings, awards, TestFlight wording or third-party logos.
