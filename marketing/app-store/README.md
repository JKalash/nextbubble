# NextBubble · App Store screenshots

Direction C, colour field. Seven screenshots per language. Each one owns a colour from
the app's meaning system: green for your words, amber for knowing what to say, clay for
their meaning, then ink, peach, mint and deep green.

| # | English | Español (España) |
|---|---|---|
| 1 | Your words. Their language. | Tus palabras. Su idioma. |
| 2 | Know what to say. | Sabrás qué contestar. |
| 3 | Get what they mean. | Pilla lo que te dicen. |
| 4 | One screenshot. The whole story. | Una captura. Toda la historia. |
| 5 | Overthinking their text? | ¿Le estás dando vueltas? |
| 6 | It picks up how you text. | Aprende cómo escribes. |
| 7 | Right where you text. | Justo donde escribes. |

## Files

- `copy.js`: every word, both languages: headlines, chats and the app's UI strings. Add a language here.
- `layout.js`: the components: colour field, auto-fitting headline, cropped product screen, the lifted callout (the real UI element, enlarged in place), and the bubble outlines that cross from one screenshot into the next.
- `shot.html?lang=en&n=1&device=iphone-6.9`: one screenshot in a browser.
- `node render.mjs [lang] [device]`: exports PNGs to `export/<lang>/<device>/` using headless Chrome. `finish.py` fixes the exact size and removes alpha.
- `CAPTURE-CHECKLIST.md`: the real app states to capture and the gaps found.
- `PREVIEW-STORYBOARD.md`: an optional 25-second preview video.

## Adding French, German, Italian or Portuguese

Copy the `es` block in `copy.js`. Write the headlines natively, don't translate them.
Localise the chats for that market and take the UI strings from the app's `.lproj` files.
Headlines shrink automatically, down to 80% of the design size, so each line you write
stays on one line. Keep each headline to two lines.
