# NextBubble onboarding on iPhone

Start with the short pass below. Run the longer checks during the same session if you are signing off a release. Record the build number, commit, iPhone model, iOS version and any step that needed outside instructions. Use an install without previous app preferences. Removing an existing copy can delete local data, and iOS can retain Keychain entries. Use a separate test device or identifier if the current data matters.

## Short acceptance pass

Use a single candidate throughout. The personal build is **284** at `4d84e6540425`. Verify the identifier before starting. An update preserves earlier preferences. Do not remove your working copy just to see the tour. Choose **Replay the tour** and mark clean-install behavior unverified if needed. No one needs to judge a language they don’t speak. Use fictional messages, even for screenshots.

For a single pre-release phone session covering Apple sign-in and sponsorship, wait for the separately configured private TestFlight export. The personal build can verify the keyboard and practice experience. It cannot verify the hosted pilot. For each issue record the step, expected result and what actually happened. Omit real chats and account details.

1. **Make it yours.** Start your own chat. Pick a fictional scene or write one. Let the partner open, answer freely, change a suggestion, then start another message. Tap **Finish** before adding it. Choose **Keep editing**, confirm the draft is intact and you can keep typing, then finish the message. Reveal the meaning. The hint should now invite you to write your reply. Check the meaning before inserting foreign wording. If the two options differ, pick the closer one or **Neither**. If both versions match, expect one draft with no vote. Writing your own version is optional. Offline practice lets you write both sides.
2. **Choose what to keep.** Check that learning starts off on a fresh profile. Try **Save habits**. After sign-in, keeping the guest exercise should require an explicit choice.
3. **Set up in one visit.** Enable the keyboard and Full Access together. Use the globe in the practice field. Copy the practice word from Notes. Try denying paste once, then retry. Confirm permanent permission separately in Settings. Defer screenshot practice and relaunch. Check that setup remembers your progress.
4. **Type at speed.** Switch between English, emoji and NextBubble. Type with both thumbs. Try backspace, a long press and undoing autocorrection. For the translation check, use a fictional chat in another language. Try writing “I might be free after work but don’t wait for me” in your own words. See if you can preview the result, insert and undo it without leaving the chat. Record any hesitation or switch to another app. Leave language accuracy to a fluent reviewer. Highlight only part of a line, try Polish and check the surrounding words.
5. **Test context.** Use two fictional chats with similar names. A vague “yeah 😅” should prompt for context. Share a screenshot, check the last speaker and fix a line. No saved history should apply before you choose a chat. In an English chat, try “I’d like to see you again but I’m not looking for anything serious.” Compare **Make plans** and **Wrap it up**. Would you keep a suggestion, edit it, write your own or leave it there? Change the chat or draft while an answer loads. An old answer must never overwrite it.
   - With English as your primary language, share a fresh two-line screenshot. Use “alguna novedad con la persona que te gusta?” as your message and “tengo una cita” as theirs. Check the speakers and open the replies without attaching a saved chat. When **Meaning in context** appears, expand it. The translation stays visible, the interpretation is labelled **One possible reading**, and the text field stays empty. Record if the option is missing. You only need to check the controls.
6. **Check control.** With edit learning on, insert a suggestion, change a word and pause for two seconds. Inspect it in **Your voice** and delete it. Try adding a reply to a draft that already has text. Edit the new words. Only the reply and your change should appear in its saved pair. Try a change with a number, then one with learning off. Neither should be kept. Leave messages unsent if you prefer. Test bulk deletion only on a disposable profile.

### Hosted pilot only

Use the [private practice checklist](../Service/practice.md#pilot-acceptance) on the same TestFlight visit. Include a relaunch and one attempt past the cap. A blocked request keeps the draft offline without spending signed-in replies. Check Apple sign-in, explicit sharing consent, live generation, revocation and deletion with a disposable test identity. Keep sales disabled. Record which steps used genuine service responses.

## Walkthrough

- [ ] Start in Airplane Mode. Lucía’s invitation plays through to the sent bubble. Only Welcome offers **Skip to setup**.
- [ ] Copy Noor’s last message, browse all three replies, pick one and send it. Restart the app in the next lesson. It should reopen that lesson.
- [ ] Guess Marta’s request before seeing its meaning. Insert a suggestion. The English explanation stays out of the draft.
- [ ] Choose your own wording. Check **Use**, **Undo** and **Keep mine**. Confirm that Undo restores the original English.
- [ ] Give Sam’s “yeah” context. Try an already correct line before fixing **should I invite jake?**. Confirm that the review unlocks only after the correction.
- [ ] Guess what Alex meant, open the lightbulb and finish the conversation. Check the five moves on the recap.
- [ ] Replay with VoiceOver, Reduce Motion and larger text. Check the reading order, message attribution, feedback and reachability of each target.

## Guided setup

- [ ] Use **Open Settings** once. In **Keyboards**, enable NextBubble and Allow Full Access. Return and tap **Try the keyboard**. No second Settings trip or false Full Access check should appear.
- [ ] Tap the practice field. Hold the globe and choose NextBubble. The app should confirm Full Access. Repeat without Full Access and check that setup stays incomplete.
- [ ] Skip switching. Check the assistance choice opens directly. Go back to the keyboard field, then defer setup and finish offline. Check **Paste allowed** on the checklist returns to the first unfinished prerequisite.
- [ ] In step three, switch to Notes. Type and copy `popcorn`. Return and tap **Check paste**. If prompted, choose **Allow Paste**. Check that the successful one-time read survives relaunch but does not confirm the permanent setting. Then open Settings, choose **Paste from Other Apps → Allow**, return and confirm your choice. The mode page should show step four.
- [ ] Repeat with **Don’t Allow Paste**. A failed read should offer the system Paste button. A Settings visit alone cannot pass the check. After one successful read, choose **I can’t find Paste from Other Apps**. Copy the practice word again and check that **Check paste** returns. Permanent permission must still need its own confirmation. Skipping keeps paste pending.
- [ ] Optionally, before testing Notes, try **Copy message** with NextBubble open. This replaces the clipboard with a tagged sample. Verify the keyboard stays open, use Paste above the keys, and check the app still requires a genuine external copy. Try the retry instructions if the keyboard cannot paste.
- [ ] Leave permanent paste permission pending and finish offline. Return from **Paste allowed** and complete it. **Continue** should return to the checklist without changing the saved assistance choice.
- [ ] Complete setup without sharing a screenshot. Home should no longer show **Finish setup**. On a separate run, try the optional **Take a practice screenshot** link. Share the screenshot to NextBubble, choose **Finish practice**, and check for four messages read. No Photos permission, saved chat or pending real capture should appear. Repeat with the title scrolled off the screen and only the last two messages and screenshot instructions visible. Expect a request for a new screenshot.
- [ ] Choose a mode. With the connection deferred, unfinished checks are gold and Home shows **Finish setup**. Reconnect for the final step. The hosted build uses Apple sign-in and explicit consent. The development build uses an API key.
- [ ] On a new hosted test account, choose **When I copy**. Check the disclosure about new copies and paused drafts. Signing in alone must leave **Allow live replies** off. Enabling it should not ask for a mode again. Repeat with **Only when I tap** on a fresh test profile.
- [ ] Leave the consent screen without enabling live replies. Check that the app asks again before enabling them. Signing out and back in should preserve the account’s saved mode with live replies off.
- [ ] Check that the reminder disappears only after all checks pass and that **Replay the tour** remains available. Leave sales off.
- [ ] With VoiceOver enabled, share a fictional non-practice chat, hide the name and exclude a line. Open a chat field on the system keyboard. Hold the globe, select NextBubble and check that VoiceOver can reach **Review screenshot** and the letter keys immediately. Check that the review omits both private details. Repeat after a fresh launch with a single globe tap. Record whether either path requires reopening the host.
- [ ] On a disposable hosted profile, save fictional practice, erase chats and wording before signing in, then finish setup. No old practice line or **Keep my voice** should return. Repeat with a sign-out between sign-in and the handoff. A normal uninterrupted sign-in should still offer the handoff.

## Private views after setup

- [ ] Open **Privacy and data** on a fresh install. Check that crash and usage sharing both start off. Local measurement must work with both off. If configured for testing, enable usage sharing alone and verify **Share these three counts** appears with local measurement. Check that counts reach the test project only after tapping. Turn sharing off again and check that local measurement still works. Record disabled integrations as unverified. Follow the [operator checks](integrations.md) for event and crash delivery.
- [ ] Using only fictional messages on a hosted test account, open a saved conversation, its wording editor and a screenshot review in turn. Check the app switcher hides the text. After the keyboard detects a session ending, confirm the prior view closes, Home offers sign-in and the previous name and messages are gone. Repeat with VoiceOver. Repeat while replaying a signed-in practice chat. The practice should close when the keyboard invalidates the login.
- [ ] While signed in, choose a few details for a group draft. Interrupt connectivity and retry. Confirm the same details stay selected, the private reason remains excluded and no draft is copied until you choose one.

## Corrections and conversation boundaries

- [ ] With Full Access granted and NextBubble previously active in another app, start a new practice chat. Check that the scene, offline draft and final rewrite use the system keyboard. Selecting an unsent rewrite must not offer keyboard translation or create a live request. In keyboard setup, verify the globe allows NextBubble. Reopen practice after setup and check the same fields again.

- [ ] With learning enabled, try two distinct edits of a reply or Polish result from “let me” to “lemme”, changing only those words. Check a later eligible result and then remove one edit in **Your voice**. The local replacement should stop. The model may still use the same word on its own. This check does not apply to translation.

- [ ] If two different suggestions in a mixed Arabizi conversation contain “habibi”, shorten only that word to “hbb” in both, pausing for two seconds each time. Check **Your voice** for the shortcut. A later mixed reply containing the same word should use the shortcut. Mark this untested if the words never occur. No need to ask the AI repeatedly.

- [ ] Give a fictional contact two style examples that mention a place and meeting later. Ask for replies to a separate vague delay with no agreed plans. Check that the suggestions keep the tone without copying the venue or promising a meeting. If languages differ, verify the explanation is readable in your own language. Ask a fluent reviewer to check the other language separately.

- [ ] Share two consecutive messages from the same person, “I never said” and “leave me alone”. Check that the preview includes both and the keyboard does not give automatic no-contact advice. Remove the first line and verify that the standalone boundary is respected. Use only a fictional conversation.
- [ ] Share an invented chat with an older invitation, a new question, “maybe” and “yeah 😅”. Hide the new question. Expect **Add my question**. Supply a different question and check the response uses the two visible answers without reviving the earlier invitation.
- [ ] Try “we’re done” followed by “please don’t” and “contact me again” from the same person. Expect advice to stop, with no draft. On a separate open invitation, check that **Wrap it up** offers no follow-up question and **Make plans** asks for details without inventing availability.
- [ ] With an existing draft, copy one fictional message, then use Paste on a saved conversation for a different message. Return to the keys and reopen replies. The first message must stay gone. Check that the draft survived.
- [ ] When available, remove only the trailing reaction from two different suggestions in one language. Pause for the edits to register. Check **Your voice** → the language → **Suggest fewer emoji**. Pause learning, resume, then delete one of the two edits. With no other evidence, the hint must disappear and stay gone after relaunch. Skip if no suitable suggestions appear.

## Simulator rehearsal

For the setup UI with simulated permissions and Apple sign-in, run `SETUP_ONLY=1 bash scripts/check-companion.sh "$DEVICE"` with a dedicated test simulator identifier.

Run `GUIDED_SETUP=1 bash scripts/check-installed-keyboard.sh` on a Mac with the iPhone 18 Pro Max and iOS 27.2 simulator runtime. The script creates and deletes its own simulator. It enables the installed keyboard and Full Access in Settings, checks for system typing keys in the private scene field, switches to NextBubble in setup using the globe when needed and leaves the first copy unread. It opens Settings from paste help, verifies that returning and copying again did not count, then reads the marked cinema message in NextBubble. The tagged sample must fail the separate cross-app check. A test app copies the word `popcorn` and verifies its own copy. NextBubble must read that word on request (using the system Paste button if necessary) while leaving permanent paste permission unconfirmed. The test app then shares a JPEG of the on-screen exercise through the system share sheet. After **Finish practice**, the companion must show the four-message receipt. On relaunch it must return to the unconfirmed paste setting.

The simulator does not press the phone’s screenshot buttons, pin Favorites, confirm permanent paste access or sign in. Use the iPhone checklist above for those steps.
