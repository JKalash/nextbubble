# My Bubbleprint: design handoff

Design for the Bubbleprint screens, December 2026. Visual source of truth: the "Bubbleprint" page of the Claude Design canvas (private): https://claude.ai/artifact/1DLbicCijutRV3pt2oaLeN

This folder is self-contained so another agent can implement it without the canvas.

| File | What it is |
| --- | --- |
| `prototype/Bubbleprint.dc.html` | The playable phone: every screen, all copy, states and behaviour. Read the markup for layout and copy and the `<script>` at the bottom for behaviour and sample data. It needs Claude Design's runtime to run, so treat it as a spec. |
| `prototype/BubbleprintMark.dc.html` | The print code explained. |
| `prototype/BubbleprintNotes.dc.html` | Founder notes → decisions → code status, as a table. |
| `print-code/mark.py` | Generator for the print code (Python, deterministic from a seed). Port it to SwiftUI `Path`. |
| `print-code/*.svg, *.png` | Reference renders: light, dark and two other seeds. |

## Principles

- Less is more. Each feature lives in one place.
- Show what it learned, not how. Conclusions with a real example, never raw evidence.
- No free-text fields on the Bubbleprint page. Nothing editable. Everything removable.
- Zero mentions of OpenAI outside one line in Account. Elsewhere say "AI", or nothing.
- Priority on My Bubbleprint: P0 **Refine with a chat** (main button) and **Share** (icon by the title). P1 **Try it** (text link).

## Look (unchanged "Quiet" tokens)

Paper `#F6F2EA` · card `#FFFFFF` (radius 20–24, hairline shadow `0 1 0 #E7E0D4`) · ink `#1B1A1F` · muted `#4A4652` / `#5C5864` · teal `#0D6B58` (deep `#09503F`, mint wash `#DDEFE7`, bright `#5FC3A8`) · clay `#9A4A22` (peach wash `#F6E3D8`) · danger `#A3302A`. Sans: Instrument Sans (UI). Serif italic: Fraunces (the sentence, examples). Primary button: ink capsule 54–56 pt. Touch targets ≥ 44 pt.

## Screens

### Home (`CompanionHome.swift`)
1. Top: app glyph left, avatar (first initial) right → Account.
2. `Hi Joe.` (`Hi.` with no name).
3. Bubbleprint card: small print code (52 pt), `Joe’s Bubbleprint`, `1 new` chip after a chat, the full sentence in serif italic teal. Tap → My Bubbleprint. **This is the only entry to the Bubbleprint.**
4. 2×2 tiles (icon in a tinted square, title, one-line subtitle):
   - Share a screenshot — "Several messages at once"
   - Back Tap — "Tap the back of your iPhone to capture" (iOS 18+; hide otherwise)
   - What it can do — "Five short examples. Changes nothing." (the tour)
   - Keyboard setup — "Checks each step on this iPhone" (real setup checks; rename from Replay setup)
5. Row: `NextBubble in iPhone Settings` / "Keyboards, Full Access, Paste" ↗ → `UIApplication.openSettingsURLString`.
6. `People  3 ›` (only when there are saved people).

### My Bubbleprint (`CompanionStyle.swift`)
Top to bottom:
1. `‹ Home` left, round share icon right.
2. Title `Joe’s Bubbleprint` (fallback `My Bubbleprint`). Meta line: `From 48 messages · English and Spanish`.
3. Hero card (mint): large animated print code (~176 pt). Then an `English | Español` segmented control, **only when there are conclusions in more than one language**. Then the sentence for the selected language, in full and never truncated (Fraunces italic 22, centred).
4. Primary button `Refine with a chat` (`Start with a chat` when nothing is learned yet) → persona picker.
5. Text link `Try it: text Joe` → twin chat.
6. `What it’s learned` · caption `Most you first`. One card per conclusion:
   - optional chip `New · from your chat with Leo`
   - conclusion sentence (sans 16 semibold)
   - one example quote in Fraunces italic clay, in quotes
   - × button (44 pt). Removes it, with an Undo toast for 5 s. **No lock, no edit, no expand.**
7. Switch `Keep learning as I type` — "Edits you make to suggestions sharpen it. Kept on this iPhone." / paused copy "Paused. What it already knows stays until you remove it."
8. Destructive text button `Forget my Bubbleprint` (with Undo).

Remove from this page: Edit signature, lock, Explore my patterns, Evidence on this iPhone, Rebuild from my writing, Words and phrases, Add a word to avoid, Add a preference, More ▾, Saved edits and examples link, Copy my style, Open a Bubbleprint (paste code / QR image / file), Manage shared links, the "Same thought, your way" block.
Vocabulary becomes a normal conclusion ("Words that are yours: lmaooo, acc, tbh"). Removing a conclusion is how you avoid it.

### Who’s texting you? (persona picker, `Maya.swift` + `PracticeChat.swift`)
- Close (×) left, `New moments` pill right (shuffles the order and advances openers).
- Title `Who’s texting you?`. Sub "They text first. Reply the way you really would. Three replies and you’re done."
- One full-width card per persona: portrait 56 pt (existing `Persona*` assets), name, `relationship · city · language`, and a grey bubble previewing their opening line for this visit.
- Personas and the details the design adds:

| Persona | Line | Texts in |
| --- | --- | --- |
| Maya | Close friend · London | English |
| Sam | Your brother | English |
| Elena | Coworker · Barcelona | Spanish |
| Nadia | Your aunt · Valencia | Spanish |
| Leo | New match · Madrid | Spanish |
| Marco | Old friend from school | English |

- The opener rotates by visit (`moments` already exist). Generate and cache the opener before showing the picker so the preview matches the first message.

### Persona chat
- Header: back, portrait, name, relationship line, `Done` (filled once you've replied at least once).
- `3 replies to go · leave anytime` above the thread. The persona sends first (typing dots, then the bubble). Composer: field `Reply to Leo` + send.
- **No preset reply buttons, no starter strings.**
- After the 3rd reply, or on Done → What changed.

### Added to your Bubbleprint (new screen)
- Print code (96 pt), title `Added to your Bubbleprint`, sub "Nothing was replaced. Remove anything that isn’t you."
- New conclusion card(s) with chip `New · Spanish` and ×.
- "More sure now": ✓ list of existing conclusions this chat reinforced.
- `See my Bubbleprint` (primary), `Chat with someone else` (link).
- **Merge rule: a chat only adds or reinforces. It never rewrites or drops an existing conclusion.**

### Try it: text Joe (`PrintTry`)
- Header: close, small print code as avatar, your name, "Your Bubbleprint · learns nothing here". `Add name` pill only when no name is known.
- Empty state: "Text Joe like a friend would." / "Ask a favour, make a plan, or say something awkward. It answers in whatever language you write."
- Replies come from the Bubbleprint in the language of the incoming message. **Remove: language picker ("Choose a language / My words"), starter strings, the per-chat data notice.**

### Share sheet (`PrintShare` + `BubbleprintLinks.swift`)
- Bottom sheet. A card preview: print code, `NEXTBUBBLE`, title, the sentence, the top three example quotes as sent bubbles.
- Line: "Sends a link to this card. Anyone with it sees the card, never your messages."
- One button `Share link` → iOS share sheet with the URL. The hosted page renders the card, and its Open Graph image is the card, so image and link are the same thing.
- Once shared: `Share again` + `Stop sharing` (revokes). **No expiry days.** A link works until stopped.
- Remove: Offline QR, separate image share, the encrypted-link expander, Manage shared links, Private backup (moves to Account).

### Account (`CompanionAccount.swift` / `Hosted/App/AccountView.swift`)
- Title = first name, "Signed in with Apple".
- Plan card: "Free beta" — "60 sets of replies, 15 second opinions and 200 translations a day. Resets at midnight." (values from `Service/free-allowance.json`).
- `AI help` switch — "Off means it’s a normal keyboard."
- Rows: `Move to a new iPhone` (backup and restore lives here now), `What leaves your iPhone`, `Help`.
- What leaves your iPhone: "Only what you ask help with, plus a few short notes from your Bubbleprint. Screenshots are read on this iPhone; only their text goes." · "Your conversations, people and the examples behind your Bubbleprint stay here." · "AI provider: OpenAI, through NextBubble’s service." **← the only OpenAI mention in the app.**
- Sign out, Delete account. No Bubbleprint row here.

## The print code (`BubbleprintMark`)
Port `print-code/mark.py` (200×200 view box):
- Three data rings at r = 93, 82, 71 with 40, 36 and 32 slots. Stroke 5.2, round caps. Slot 0 of each ring is always empty. Runs of up to 4 set bits join into one arc. Today the bits come from a seeded random. **In the share version they encode the link ID plus error correction, never the Bubbleprint text.**
- Finder: clay dot at the top of the outer ring (`#C96F43`).
- Ridges: 6 open wavy loops, r = 57 − 5.3·i, small sine wobble from the seed, each broken once like a fingerprint. Teal stroke 2.1. Drawn from the person's Bubbleprint seed. Pure decoration, never data.
- Centre: ink circle r = 21 with the two app bubbles (paper and `#5FC3A8`).
- Motion: ring 0 and ring 2 rotate clockwise over 90 s and 150 s, ring 1 counter-clockwise over 120 s, ridges breathe (scale 1 → 1.035 over 6 s), loops draw in when the print changes. Reduce Motion: static. Static while sharing or scanning.
- Dark: ink becomes paper, ridges `#5FC3A8`, finder `#E39A6E`.

## Implementation notes and flags
- **Name:** Sign in with Apple returns `fullName` only on the first authorisation and only if shared. Save the given name then, on this device only. If it's missing, ask only via `Add name` in Try it.
- **Sentence and order:** have the model score each conclusion for how distinctive it is (0–1) against typical texting. Sort the list by that score. Build the sentence from the top three. Drop any conclusion without a usable example from your own messages. Generic habits (lowercase, no full stops) sink to the bottom.
- **One Bubbleprint, per-language sections:** tag each conclusion with its language. The switch filters. Persona chats add to the persona's language.
- **New work:** the What changed screen, universal links that open a shared card in the app (replaces paste-a-code), a hosted card page with an OG image, the distinctiveness score, and persona city and language metadata. Camera scanning of the print code needs a custom decoder (App Clip Codes are Apple-only), so it's later and optional. The link always works.
- **Strings:** search the whole app (Swift and `.lproj` / `.xcstrings`) for "OpenAI" and replace with "AI" or remove, except the Account line above.
- Out of scope: keyboard (autocorrect, swipe), onboarding, Pro.
