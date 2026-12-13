# NextBubble onboarding on iPhone

Run this before merging. Record the build number, commit, iPhone model, iOS version and any step that needed outside instructions. Use an install without previous app preferences. Removing an existing copy can delete local data, and iOS can retain Keychain entries. Use a separate test device or identifier if the current data matters.

## Walkthrough

- [ ] Start in Airplane Mode. Lucía’s invitation plays through to the sent bubble. Only Welcome offers **Skip to setup**.
- [ ] Copy Noor’s last message, browse all three replies, pick one and send it. Restart the app in the next lesson. It should reopen that lesson.
- [ ] Guess Marta’s request before seeing its meaning. Insert a suggestion. The English explanation stays out of the draft.
- [ ] Choose your own wording. Check **Use**, **Undo** and **Keep mine**. Confirm that Undo restores the original English.
- [ ] Give Sam’s “yeah” context. Try an already correct line before fixing **should I invite jake?**. Confirm that the review unlocks only after the correction.
- [ ] Guess what Alex meant, open the lightbulb and finish the conversation. Check the five moves on the recap.
- [ ] Replay with VoiceOver, Reduce Motion and larger text. Check the reading order, message attribution, feedback and reachability of each target.

## Guided setup

- [ ] Add NextBubble in Settings and return. If the app cannot confirm the installation, tap **I added NextBubble**. You should reach Full Access without another visit to the keyboard list. Neither returning nor tapping that button should pass the check.
- [ ] Turn on Full Access. Hold the globe in the real practice field and select NextBubble. Verify the app confirms the switch. Repeat without Full Access to make sure that setup stays incomplete.
- [ ] Skip switching and tap **Back** from screenshot practice. Return to the keyboard field without seeing paste permission. Skip again and finish offline. From the checklist, tap **Paste allowed**. Check that the missing keyboard step comes first and that **Back** returns to the checklist.
- [ ] Copy the cinema message. This replaces the clipboard. Use the actual keyboard’s **Paste** control and accept the system prompt if it appears. Only confirm **I chose Allow** after choosing **Allow** in Settings. Quit and reopen during setup to check the first unfinished step.
- [ ] On a separate fresh run, if iOS prompts for paste on the first attempt, choose **Don’t Allow Paste**. Use **Paste didn’t work?** and check the Settings path. Returning alone must leave the check pending. Tap **Copy and try again** and use NextBubble’s **Paste** button. Confirm that the sample succeeds before the app asks about permanent permission. If no prompt appeared, record that separately.
- [ ] Take the practice screenshot. Check that taking it alone has no effect. Add NextBubble to Favorites, share the screenshot to it and choose **Finish practice**. Return and check for four messages read. No Photos permission, saved chat or pending real capture should appear. Repeat with the title scrolled off the screen and only the last two messages and screenshot instructions visible. Expect a request for a new screenshot.
- [ ] Leave permanent paste permission pending, complete sharing and finish offline. Return to **Paste allowed** on the checklist. After confirming your choice, **Continue** should return to that checklist with sharing still checked and the connection still pending.
- [ ] Choose a mode. With the connection deferred, unfinished checks are gold and Home shows **Finish setup**. Reconnect for the final step. The hosted build uses Apple sign-in and explicit consent. The development build uses an API key.
- [ ] On a new hosted test account, choose **When I copy**. Check the disclosure about new copies and paused drafts. Signing in alone must leave **Allow live replies** off. Enabling it should not ask for a mode again. Repeat with **Only when I tap** on a fresh test profile.
- [ ] Leave the consent screen without enabling live replies. Check that the app asks again before enabling them. Signing out and back in should preserve the account’s saved mode with live replies off.
- [ ] Check that the reminder disappears only after all checks pass and that **Replay the tour** remains available. Leave sales off.
- [ ] With VoiceOver enabled, share a fictional non-practice chat, hide the name and exclude a line. Open a chat field on the system keyboard. Hold the globe, select NextBubble and check that VoiceOver can reach **Review screenshot** and the letter keys immediately. Check that the review omits both private details. Repeat after a fresh launch with a single globe tap. Record whether either path requires reopening the host.

## Private views after setup

- [ ] Using only fictional messages on a hosted test account, open a saved conversation, its wording editor and a screenshot review in turn. Check the app switcher hides the text. After the keyboard detects a session ending, confirm the prior view closes, Home offers sign-in and the previous name and messages are gone. Repeat with VoiceOver.
- [ ] While signed in, choose a few details for a group draft. Interrupt connectivity and retry. Confirm the same details stay selected, the private reason remains excluded and no draft is copied until you choose one.

## Simulator rehearsal

For the setup UI with simulated permissions and Apple sign-in, run `SETUP_ONLY=1 bash scripts/check-companion.sh "$DEVICE"` with a dedicated test simulator identifier.

Run `GUIDED_SETUP=1 bash scripts/check-installed-keyboard.sh` on a Mac with the iPhone 18 Pro Max and iOS 27.2 simulator runtime. The script creates and deletes its own simulator. It enables the installed keyboard and Full Access in Settings, switches using the globe when needed and leaves the first copy unread. It opens Settings from paste help, verifies that returning and copying again did not count, then reads the marked cinema message in NextBubble. It skips permanent paste permission. A separate test app shares a JPEG of the on-screen exercise through the system share sheet. After **Finish practice**, the companion must show the four-message receipt. On relaunch it must return to the unconfirmed paste setting.

The simulator does not press the phone’s screenshot buttons, pin Favorites, confirm permanent paste access or sign in. Use the iPhone checklist above for those steps.
