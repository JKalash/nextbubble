# Original design brief for the five offline lessons

**December 13 update.** Keep the offline tour as the guided path. The current [working plan](next-steps.md) and [device checklist](onboarding-device-check.md) supersede the original entry, permission order and six-step setup below. The separate three-turn practice path can use OpenAI after explicit disclosure and a tap. Anonymous practice is restricted to a configured private pilot. Screenshot setup is optional.

**Goal.** A new user should (1) *get* NextBubble and want it, then (2) leave with a keyboard that is fully set up. Today the app has three static demo stories (`ConversationDemoView`), a checklist (`QuickSetupView`) and a practice screen (`KeyboardPracticeView`). Replace all three with one flow: **Act 1, five hands-on lessons (~4 min)**, then **Act 2, six guided setup steps (~3 min)**, each verified live.

**Source of truth for look, copy and interaction:** the prototype in [`docs/onboarding-prototype/`](onboarding-prototype/). 13 `.dc.html` files, one per screen. They won't run outside Claude Design; read them as specs. Copy, colours, sizes, step order and every state (`phase` values in each file's script) are final unless this brief says otherwise. The owner can play the live version on their canvas.

## Principles (don't break these)

1. **Base cases only.** Teach five moves. Everything else (Polish, Remember, saved chats, highlight-to-translate, group drafts) is listed as "discover later", not taught.
2. **One instruction at a time.** Every screen has exactly one highlighted thing to tap (the `halo` pulse). Nothing else competes.
3. **Do, don't read.** Each lesson ends only after the user has performed the move. Guesses come *before* reveals.
4. **Warm, elegant, a little playful.** Not childish and not a work app. No cartoon mascot, no chunky game buttons, no emoji in UI chrome (emoji in chat content are fine).
5. **Honest.** Setup copy says exactly what is sent and what stays on the phone. Never claim a step is done unless we detected it.
6. **Offline until sign-in.** Act 1 and setup steps 1–5 make no network calls.

## Visual system

| Token | Value | Use |
|---|---|---|
| Ground | `#FBF7F2` | All onboarding screens |
| Card | `#FFFFFF`, radius 22–24, shadow `0 1 0 #EDE5DA` + soft drop | Chat cards, panels |
| Ink / muted | `#1C1B22` / `#55515E`, `#6B6773` | Text |
| Action teal | `#0E7C66` (wash `#EAF7F2`, dark text `#0B6654`) | Primary actions, your bubbles, progress |
| Meaning | `#9A4A22` in **Fraunces italic** (wash `#FBEAE0`) | Every translation/meaning. Users learn "peach italic = what it means" |
| Spark gold | `#E9B44C` (text `#8A6418`) | Points, celebration, lightbulb |
| Their bubble | `#F3EFEA` | Incoming messages |
| Keyboard mock | `#E9E4DC`, keys white, strip `#FBF7F2` | Simulated NextBubble keyboard |

- **Fonts:** headings in **Fraunces** (500, italic accents), UI in **Plus Jakarta Sans**. Both are SIL OFL. Bundle the font files and the licence in the app (`UIAppFonts`). Use them **only in onboarding**. The keyboard extension keeps system fonts.
- **Primary button:** ink pill, 56pt tall, full width. The completion button turns teal.
- **Guide avatar:** the app icon's two bubbles in a dark circle, next to a white speech card ("**Bold step.** Muted explanation.").
- **Motion:** bubbles drop in with a slight overshoot (≈0.55s), sheets slide up (0.5s), a typing indicator appears before each incoming message, a halo pulses on the one target, wrong answers shake twice, checkmarks pop. **Respect Reduce Motion:** swap to fades and drop the halo.
- **Accessibility:** Dynamic Type up to at least XL without clipping (chat cards scroll), VoiceOver labels on every simulated control, 44pt targets.

## Act 1: lessons (in-app simulations, not the real keyboard)

Build these as SwiftUI scenes inside the app. The "keyboard" is a drawn mock with a working suggestion strip. Shared chrome: close (×) back to Welcome, a 5-segment progress bar, a sparks counter (+10 per lesson), "Moment N of 5" eyebrow + serif title, chat card, guide card, message field with a send button, keyboard mock, completion sheet (Replay / Next).

| Screen | File | Scenario | User does | Teaches |
|---|---|---|---|---|
| Welcome | `Main` | Looping demo: Lucía's Spanish invite → meaning → idea → sent | "Show me how it works" / "Skip to setup" | The promise |
| 1 | `Lesson1` | Noor: "are you still coming tonight??" "lina thinks you're bailing 😭" "be honest 👀". You're exhausted. | Tap bubble → Copy → thinking → browse all 3 ideas (Next is the target until all seen) → tap one → send | Copy → 3 *different decisions* → you send |
| 2 | `Lesson2` | Marta (flatmate's mum) asks in Spanish to water plants Saturday | **Guess first** (3 options, one right) → Copy → meaning line appears → ideas in Spanish with English underneath → pick → send | Meaning line; only the Spanish is inserted |
| 3 | `Lesson3` | Same chat; you want to say something not suggested | Pick 1 of 3 intents → it types English into the field → pause → "In Spanish" preview → Use / Keep mine → Undo shown → send | Translate-your-own; nothing changes without a tap; Undo |
| 4 | `Lesson4` | Sam: "yeah 😅" after "should I invite jake?" | Copy "yeah" → **quiz: why can't it help?** → strip: "“yeah” to what?" → Share a screenshot (flash, corner preview) → share sheet → NextBubble → **review: one line has the wrong speaker; tap it to fix** → Use in keyboard → pick → send | Screenshot path; checking speakers |
| 5 | `Lesson5` | Alex: "haha maybe!" "work is insane this month tbh" after you asked them out | **Gut check** (no right answer) → ideas → lightbulb glows → second-opinion sheet (what they said / what you can't know / a good next step) → pick → send | Lightbulb; no mind-reading |
| Recap | `Recap` | | Five moves as a list + "discover later" chips → "Set up my keyboard" | Retention |

The idea texts, quiz options, coach lines and completion copy are all in each file's `static` arrays and `coach` maps. Use them verbatim. Make lesson content data-driven (a `Lesson` model with phases) so copy can be edited without layout changes.

## Act 2: guided setup (real system state, verified)

A 6-segment progress bar, one step per screen, a live status pill (spinner → popping check), and the primary button switches from "Open Settings" to teal "Continue" only after the step is detected. Re-check on `scenePhase == .active` (the user returns from Settings), and also poll every ~1s while the screen is visible.

| # | File | Step | How to detect "done" | Notes |
|---|---|---|---|---|
| 1 | `Setup1` | Add the keyboard | `UITextInputMode.activeInputModes` contains our keyboard bundle id | Animated Settings path: General › Keyboard › Keyboards › Add New Keyboard… › NextBubble. Open with `UIApplication.openSettingsURLString`. |
| 2 | `Setup2` | Full Access | The existing `KeyboardSetupCheck.keyboardAvailableAt`. The keyboard can only write it with Full Access. **Problem:** it's only written once the keyboard has *opened*, so step 2 can only go green after step 3's practice. Either merge the check into step 3 or show "We'll confirm on the next step". | "Goes to the AI / stays on your phone" panel; "Skip for now" allowed (typing still works) |
| 3 | `Setup3` | Switch to NextBubble | The keyboard opens inside an in-app practice field: a real `TextField`, not a mock. Detect via the existing setup record or a new "opened in onboarding field" marker | Teach "hold globe → pick NextBubble". Mock only the instructions, not the keyboard. |
| 4 | `Setup4` | Paste | Part 1: the user copies a sample tagged with the existing practice marker (`KeyboardPracticeSample.marker`). The keyboard reads it → `recordSamplePaste`. Part 2 (Allow permanently): **iOS doesn't expose this setting.** Mark it done when an automatic read succeeds with no prompt, or offer "I chose Allow" as a manual confirm. | Reuse `PastePermissionHelp` copy. The iOS paste alert is the system's own; our screen only explains it. |
| 5 | `Setup5` | Share screenshots | The user screenshots an in-app practice chat → Share → NextBubble → the share extension delivers a capture whose text matches the practice chat → done | Explain More → Favorites → +. **No Photos permission** (state this). Allow skip. |
| 6 | `Ready` | Mode + sign-in + done | Mode writes `preferences.automaticReplies`. Hosted: Sign in with Apple → existing consent screen → `liveRepliesAvailable`. Developer build: "Add API key" instead. | "Not now, keep practising offline" allowed. The final checklist shows real states; anything skipped is gold, not green. |

The progress through Act 2 must persist. Relaunching mid-setup resumes at the first incomplete step. Home keeps a single "Finish setup" card until every step is green. It replaces `KeyboardSetupCheck.nextStep` messaging and uses the same checks.

## What to remove or replace

- `ConversationDemoView` + `SampleStory`: replaced by Act 1. The offline sample content can be dropped; the lessons carry their own.
- `QuickSetupView` checklist and `KeyboardPracticeView`: replaced by Act 2. Keep `PastePermissionHelp`, `KeyboardSetupCheck` and the practice marker, which are now used by the new steps.
- The Back Tap / capture-shortcut onboarding: **gone** (shortcut removed). Leave `CaptureShortcutView` reachable from Settings only if it still exists for power users; don't mention it in onboarding.
- First launch → Welcome. Home → "Replay the tour" entry.

## Out of scope

The keyboard extension's own UI, new AI features, real network calls in lessons, and the allowance size (`[DAILY ALLOWANCE]` placeholder on `Ready`; leave it configurable).

## Done means

1. On a fresh install, a user reaches a fully configured keyboard following only the highlighted targets, with no other instructions.
2. Each Act 2 step goes green only on real detection (or an explicit manual confirm where iOS hides the state: paste "Allow").
3. Lessons work in airplane mode, with VoiceOver, and with Reduce Motion.
4. Tests:
   - UI tests walk every lesson phase.
   - Setup screens are tested with the detection layer stubbed: not added / added without Full Access / ready.
   - Resume after relaunch is tested.
5. Screenshots of each screen are added to the gallery (`showcase/`). They must use fictional chats only.
6. **Device check:** the owner runs it on their iPhone, from a clean install, before merge.
