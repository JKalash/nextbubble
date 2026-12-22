import XCTest

@MainActor extension XCUIApplication {
    // The hosted app no longer displays individual cue chips. Read the persisted
    // account state on a new launch without rerunning the setup seeds.
    func checkPractice(learning: Bool, edits: Bool? = nil, cues: [String],
                       file: StaticString = #filePath, line: UInt = #line) {
        let expectEdits = edits ?? learning
        terminate()
        launchEnvironment["CHECK_LEARNING"] = "1"
        launch()
        let status = staticTexts["fixture.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 8), file: file, line: line)
        let report = status.label
        if cues.isEmpty {
            XCTAssertEqual(report, "typing=\(learning) edits=\(expectEdits) empty", file: file, line: line)
        } else {
            XCTAssertTrue(report.hasPrefix("typing=\(learning) edits=\(expectEdits) practice: "), report,
                          file: file, line: line)
            for cue in cues { XCTAssertTrue(report.contains(cue), report, file: file, line: line) }
        }
    }
}

@MainActor final class UX: XCTestCase {
    let app = XCUIApplication()
    func launch(_ home: Bool, large: Bool = false, entry: String? = nil) {
        continueAfterFailure = false
        let trial = app.launchEnvironment["SETUP_TRIAL"] ?? UUID().uuidString
        app.launchEnvironment["SETUP_TRIAL"] = trial
        // Isolate legacy editors from the real V2 journey. Entry points are
        // available only in the isolated simulator host.
        app.launchEnvironment["UX_ENTRY"] = entry
        app.launchArguments = ["-onboardingSetupActive", "NO"]
        if home { app.launchArguments += ["-firstRun.v2.\(trial).done", "YES"] }
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"] }
        app.launch()
    }
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func tap(_ text: String) {
        let item = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        guard item.waitForExistence(timeout: 5) else { shot("missing" + text); XCTFail(app.debugDescription); return }
        item.tap()
    }
    private func openPracticeComparison(fromSettings: Bool, same: Bool = false) {
        if same { app.launchEnvironment["PRACTICE_SAME"] = "1" }
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        launch(true, entry: "voice")
        XCTAssertFalse(app.buttons["Forget practice patterns"].exists)
        tap("Practice a conversation")
        tap("A match in Madrid")
        if !fromSettings { shot("PracticeScene") }
        button("voice.begin")
        let meaning = app.buttons["See meaning"].firstMatch
        XCTAssertTrue(meaning.waitForExistence(timeout: 5))
        // XCUI can report a 44-point target as 43.99999999999997 after layout.
        XCTAssertGreaterThanOrEqual(meaning.frame.height, 44 - 1e-9)
        meaning.tap()
        XCTAssertTrue(app.staticTexts["still around?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Write your reply in your own language."].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Tap See meaning'")).firstMatch.exists)
        if !fromSettings { shot("PracticeMeaning") }
        let field = app.descendants(matching: .any)["voice.message"].firstMatch
        field.tap()
        field.typeText("maybe later")
        tap("Say it in Spanish")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'igual luego'")).firstMatch.waitForExistence(timeout: 5))
        if !fromSettings { shot("PracticeTranslation") }
        tap("igual luego")
        app.buttons["voice.send"].tap()
        for message in ["can u wait", "ill let u know"] {
            XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS 'stuck'")).firstMatch.waitForExistence(timeout:5))
            field.tap()
            field.typeText(message)
            app.buttons["voice.send"].tap()
        }
        if same {
            XCTAssertTrue(app.staticTexts["voice.same"].waitForExistence(timeout: 6))
            return
        }
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Let me check'")).firstMatch
        guard first.waitForExistence(timeout: 6) else {
            shot("MissingPracticeChoices")
            return XCTFail(app.debugDescription)
        }
        if !fromSettings { shot("OpenAIPracticeChoices") }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'lemme check'")).firstMatch.exists)
        first.tap()
        XCTAssertTrue(app.staticTexts["voice.preference"].waitForExistence(timeout: 3))
    }

    func testPracticeRewritesStayWithTheirOwnChoice() {
        openPracticeComparison(fromSettings: true)
        let field = app.descendants(matching: .any)["voice.rewrite"].firstMatch
        let correction = app.staticTexts["voice.correction"]
        let original = "gimme a sec"
        let edit = "lemme check and get back to you"
        tap("Neither")
        field.tap()
        field.typeText(original)
        XCTAssertFalse(correction.exists)

        tap("Let me check")
        XCTAssertNotEqual(field.value as? String, original)
        XCTAssertFalse(correction.exists)
        field.tap()
        field.typeText(edit)
        XCTAssertTrue(correction.waitForExistence(timeout: 3))
        tap("lemme check and get back to u")
        XCTAssertFalse(correction.exists)
        XCTAssertNotEqual(field.value as? String, edit)
        tap("Neither")
        XCTAssertEqual(field.value as? String, original)
        XCTAssertFalse(correction.exists)
        tap("Close practice")
        app.alerts.buttons["Keep editing"].tap()
        XCTAssertEqual(field.value as? String, original)
        tap("Let me check")
        XCTAssertEqual(field.value as? String, edit)
        XCTAssertTrue(correction.exists)
        app.swipeUp()
        app.switches["voice.optin"].firstMatch.switches.firstMatch.tap()
        tap("Save habits")
        XCTAssertTrue(app.staticTexts["Habits saved to this profile"].waitForExistence(timeout: 5))
        app.buttons["voice.done"].tap()
        let group = app.buttons["English · 1 edit"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.tap()
        XCTAssertTrue(app.staticTexts[edit].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts[original].exists)
    }

    func testIdenticalPracticeWordingAllowsAnEditWithoutVoting() {
        openPracticeComparison(fromSettings: true, same: true)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Neither'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["voice.preference"].exists)
        let rewrite = app.descendants(matching: .any)["voice.rewrite"].firstMatch
        XCTAssertTrue(rewrite.waitForExistence(timeout: 4))
        shot("PracticeSameWording")
        rewrite.tap()
        rewrite.typeText("lemme check and get back to you")
        XCTAssertTrue(app.staticTexts["voice.correction"].waitForExistence(timeout: 4))
        app.swipeUp()
        let optIn = app.switches["voice.optin"].firstMatch
        XCTAssertEqual(optIn.value as? String, "0")
        optIn.switches.firstMatch.tap()
        tap("Save habits")
        XCTAssertTrue(app.staticTexts["Habits saved to this profile"].waitForExistence(timeout: 5))
        app.buttons["voice.done"].tap()
        let group = app.buttons["English · 1 edit"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.tap()
        XCTAssertTrue(app.staticTexts["lemme check and get back to you"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["voice.preference.saved"].exists)
        group.tap()
        tap("Forget practice edits and patterns")
        tap("Delete practice learning")
        XCTAssertTrue(group.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Forget all automatic learning"].exists)
        app.terminate()
        launch(true, entry: "voice")
        XCTAssertTrue(app.buttons["Practice a conversation"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(group.exists)
        XCTAssertFalse(app.buttons["Forget practice edits and patterns"].exists)
    }

    func testPreferenceIsOptionalAndForgettable() {
        openPracticeComparison(fromSettings: true)
        app.swipeUp()
        let optIn = app.switches["voice.optin"].firstMatch
        XCTAssertEqual(optIn.value as? String, "0")
        optIn.switches.firstMatch.tap()
        tap("Save habits")
        XCTAssertTrue(app.staticTexts["Habits saved to this profile"].waitForExistence(timeout: 5))
        app.buttons["voice.done"].tap()
        let saved = app.staticTexts["voice.preference.saved"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        // An earlier guest exercise used Arabizi. This fixture has never typed it.
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Arabizi'")).firstMatch.exists)
        shot("Voice")
        tap("Forget practice patterns")
        XCTAssertTrue(saved.waitForNonExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Forget all automatic learning"].exists)
    }

    private func openPracticeIdeas(large: Bool = false) -> XCUIElement {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        launch(true, large: large, entry: "voice")
        tap("Practice a conversation")
        tap("A match in Madrid")
        button("voice.begin")
        tap("See meaning")
        tap("stuck")
        let card = app.descendants(matching: .any)["voice.idea"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        return card
    }

    func testBrowsePracticeIdeasWithLargerText() {
        let card = openPracticeIdeas(large: true)
        XCTAssertTrue(card.label.contains("yeah, what did you have in mind?"))
        shot("PracticeIdeasLarge")
        app.buttons["voice.next"].tap()
        XCTAssertTrue(card.label.contains("2 of 3"))
        tap("Write my own")
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let draft = app.descendants(matching: .any)["voice.message"].firstMatch
        draft.typeText("on my way")
        XCTAssertEqual(draft.value as? String, "on my way")
        XCTAssertTrue(app.staticTexts["0 of 3 messages"].exists)
    }

    func testBrowsePracticeIdeasBeforeInserting() {
        let card = openPracticeIdeas()
        let draft = app.descendants(matching: .any)["voice.message"].firstMatch
        let send = app.buttons["voice.send"]
        XCTAssertTrue(card.label.contains("1 of 3"))
        XCTAssertTrue(card.label.contains("yeah, what did you have in mind?"))
        XCTAssertFalse(card.label.contains("puede ser"))
        XCTAssertFalse(send.isEnabled)
        shot("PracticeIdeas")
        card.swipeLeft()
        XCTAssertTrue(card.label.contains("2 of 3"))
        app.buttons["voice.next"].tap()
        XCTAssertTrue(card.label.contains("3 of 3"))
        app.buttons["voice.previous"].tap()
        XCTAssertTrue(card.label.contains("maybe, where are you?"))
        XCTAssertFalse(send.isEnabled)
        app.buttons["voice.insert"].tap()
        XCTAssertEqual(draft.value as? String, "puede ser, dónde estás?")
        XCTAssertFalse(card.exists)
        XCTAssertTrue(app.staticTexts["0 of 3 messages"].exists)
        tap("Close practice")
        app.alerts.buttons["Keep editing"].tap()
        XCTAssertEqual(draft.value as? String, "puede ser, dónde estás?")
        tap("Undo")
        XCTAssertFalse(send.isEnabled)
        tap("stuck")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.label.contains("1 of 3"))
        app.buttons["voice.next"].tap()
        app.buttons["voice.insert"].tap()
        send.tap()
        XCTAssertTrue(app.staticTexts["Them. en el parque"].waitForExistence(timeout: 5))
        tap("Close practice")
        app.alerts.buttons["Discard and close"].tap()
        XCTAssertTrue(app.buttons["Practice a conversation"].firstMatch.waitForExistence(timeout: 5))
    }

    func testFinishPracticeProtectsUnsentDraft() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        launch(true, entry: "voice")
        tap("Practice a conversation")
        tap("A match in Madrid")
        button("voice.begin")
        let field = app.descendants(matching: .any)["voice.message"].firstMatch
        let ready = app.buttons.matching(NSPredicate(format: "label CONTAINS 'stuck'")).firstMatch
        // Both submitted lines are filtered. A third would trigger the live comparison.
        for line in ["meet at 6", "maybe 7"] {
            XCTAssertTrue(ready.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(line)
            app.buttons["voice.send"].tap()
        }
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Them. a las siete sí, te va bien?"].waitForExistence(timeout: 4))
        let draft = "let me check"
        field.tap()
        field.typeText(draft)
        let finish = app.buttons["voice.finish"]
        finish.tap()
        let cancel = app.alerts.buttons["Keep editing"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        shot("PracticeUnsent")
        cancel.tap()
        XCTAssertEqual(field.value as? String, draft)
        XCTAssertTrue(app.staticTexts["2 of 3 messages"].exists)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 4))
        field.typeText(" again")
        XCTAssertEqual(field.value as? String, draft + " again")

        finish.tap()
        app.alerts.buttons["Discard and finish"].tap()
        let optIn = app.switches["voice.optin"].firstMatch
        XCTAssertTrue(optIn.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["maybe 7"].exists)
        XCTAssertFalse(app.staticTexts[draft + " again"].exists)
        optIn.switches.firstMatch.tap()
        XCTAssertTrue(app.buttons["voice.save"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["voice.save"].label, "Turn on edit learning")
    }

    private func saveFilteredPractice() {
        tap("A match in Madrid")
        tap("Practice my wording offline")
        let field = app.descendants(matching: .any)["voice.message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("meet at 6")
        app.buttons["voice.send"].tap()
        app.buttons["voice.finish"].tap()
        let optIn = app.switches["voice.optin"].firstMatch
        XCTAssertTrue(optIn.waitForExistence(timeout: 5))
        optIn.switches.firstMatch.tap()
        tap("Turn on edit learning")
        XCTAssertTrue(app.staticTexts["Learning is on for future edits. No practice data saved."].waitForExistence(timeout: 5))
    }

    func testFilteredPracticeOnlyEnablesEditLearning() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true, entry: "voice")
        tap("Practice a conversation")
        saveFilteredPractice()
        XCTAssertFalse(app.staticTexts["Habits saved to this profile"].exists)
        app.buttons["voice.done"].tap()
        tap("Learning controls")
        tap("My Bubbleprint")
        let learning = app.switches["style.learning"].firstMatch
        XCTAssertTrue(learning.waitForExistence(timeout: 5))
        XCTAssertEqual(learning.value as? String, "1")
        XCTAssertFalse(app.buttons["Forget practice patterns"].exists)
    }

    func testPracticeLimitPreservesDraftAndFinishesOffline() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        app.launchEnvironment["PRACTICE_LIMIT"] = "1"
        launch(true, entry: "voice")
        tap("Practice a conversation")
        tap("A match in Madrid")
        button("voice.begin")
        tap("See meaning")
        let field = app.descendants(matching: .any)["voice.message"].firstMatch
        field.tap()
        field.typeText("maybe later")
        tap("Say it in Spanish")
        XCTAssertTrue(app.staticTexts["The free practice limit was reached. Keep going offline. You write both sides."].waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "maybe later")
        XCTAssertFalse(app.buttons["Rewrite"].exists)
        app.buttons["voice.send"].tap()
        for line in ["wait for me pls", "where r u"] {
            field.tap()
            field.typeText(line)
            app.buttons["voice.send"].tap()
        }
        XCTAssertTrue(app.switches["voice.optin"].firstMatch.waitForExistence(timeout: 5))
    }

    func testSponsoredPractice() {
        openPracticeComparison(fromSettings: false)
        tap("Neither")
        XCTAssertTrue(app.staticTexts["voice.preference"].waitForNonExistence(timeout: 3))
        let rewrite = app.descendants(matching: .any)["voice.rewrite"].firstMatch
        XCTAssertTrue(rewrite.waitForExistence(timeout: 4))
        rewrite.tap()
        rewrite.typeText("gimme a sec")
        app.swipeUp()
        button("voice.done")
        XCTAssertTrue(app.buttons["Practice a conversation"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Forget practice patterns"].exists)
    }

    private func button(_ key: String, line: UInt = #line) {
        let control = app.buttons[key].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 7), key, line: line)
        XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 5), key, line: line)
        control.tap()
    }

    private func openGuestHandoff(hostPrefix: String = "freshsetup-", learn: Bool = true,
                                  filtered: Bool = false) {
        app.launchEnvironment["SETUP_FIXTURE"] = "allowed"
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = hostPrefix + UUID().uuidString.lowercased() + ".invalid"
        launch(false)
        button("maya.start")
        let field = app.descendants(matching: .any)["maya.message"].firstMatch
        let replies = filtered ? ["meet at 6", "maybe 7", "8 for sure"] : ["7abibi wait pls", "where r u hala2", "omw now"]
        for line in replies {
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(line)
            button("maya.send")
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
        XCTAssertTrue(app.staticTexts["Your Bubbleprint grows as you text."].waitForExistence(timeout: 7))
        XCTAssertFalse(app.staticTexts["Here’s you so far"].exists)
        shot("VoicePractice")
        button(learn ? "maya.learn" : "maya.decline")
        XCTAssertTrue(app.staticTexts["Add the keyboard."].waitForExistence(timeout: 5))
        button("Next")
        let composer = app.descendants(matching: .any)["live.field"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        composer.tap()
        XCTAssertFalse(app.buttons["Turn on"].exists)
        composer.typeText("yeah")
        button("live.suggestion")
        button("live.send")
        button("Next")
        XCTAssertTrue(app.buttons["first.signIn.apple"].waitForExistence(timeout: 7))
    }

    // Mirrors FirstRunCase.tryCopy: hold Lucía's last message, copy, insert,
    // send, then the screenshot lesson before the paste check.
    private func finishCopyDemo() {
        let message = app.buttons["paste.message"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 7))
        message.press(forDuration: 0.6)
        button("paste.copy")
        button("paste.insert")
        button("paste.send")
        button("Next")
        button("Take a screenshot")
        button("Screenshot preview")
        button("NextBubble")
        button("Next")
        button("Later")
        button("Done")
        button("Account and plan")
    }

    private func expandAccountPrivacy() {
        let control = app.descendants(matching: .any)["Privacy and data"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        if !control.isHittable { app.swipeUp() }
        if !app.buttons["How your data is used"].exists { control.tap() }
        XCTAssertTrue(app.buttons["How your data is used"].waitForExistence(timeout: 5))
    }

    // No practice traits carry over. Learning follows the first-screen
    // agreement after sign-in unless they chose "Don't learn from me".
    private func checkGuestStayedSeparate(live: Bool, learning on: Bool = false) {
        let toggle = app.switches["AI help"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, live ? "1" : "0")
        app.checkPractice(learning: on, cues: [])
    }

    func testFilteredExerciseDoesNotOfferEmptyTransfer() {
        openGuestHandoff(filtered: true)
        button("first.signIn.apple")
        finishCopyDemo()
        XCTAssertFalse(app.alerts["Keep this practice?"].exists)
        checkGuestStayedSeparate(live: true, learning: true)
    }

    func testDecliningEditLearningDoesNotReofferGuestPractice() {
        openGuestHandoff(learn: false)
        button("first.signIn.apple")
        finishCopyDemo()
        XCTAssertFalse(app.alerts["Keep this practice?"].exists)
        checkGuestStayedSeparate(live: true)
    }

    func testApprovedPracticeTransfersWithoutAnotherQuestion() {
        openGuestHandoff()
        button("first.signIn.apple")
        finishCopyDemo()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.checkPractice(learning: true, cues: ["lowercase", "Arabizi"])
    }

    func testEraseBeforeSignInDiscardsPracticeAndRefreshesSignIn() {
        openGuestHandoff()
        button("first.signIn.later")
        finishCopyDemo()
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout: 5))
        expandAccountPrivacy()
        tap("Erase chats and wording")
        tap("Erase from this iPhone")
        XCTAssertTrue(app.staticTexts["Chats, captures, wording and local counts erased."].waitForExistence(timeout: 5))
        button("Simulate sign-in")
        let toggle = app.switches["AI help"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        button("Home")
        tap("My Bubbleprint")
        let learning = app.switches["style.learning"].firstMatch
        XCTAssertTrue(learning.waitForExistence(timeout: 5))
        XCTAssertEqual(learning.value as? String, "1")
        XCTAssertTrue(learning.label.contains("Learning from typing only"), learning.label)
        XCTAssertFalse(learning.label.localizedCaseInsensitiveContains("Edits you make to suggestions"), learning.label)
        XCTAssertFalse(learning.label.localizedCaseInsensitiveContains("sharpen"), learning.label)
        app.checkPractice(learning: true, edits: false, cues: [])
    }

    // Practice moves to the account at sign-in. Signing out and back in to
    // the same account asks nothing and keeps that Bubbleprint.
    func testSignOutKeepsPracticeOnTheAccount() {
        openGuestHandoff(hostPrefix: "low-")
        button("first.signIn.apple")
        finishCopyDemo()
        button("Sign out")
        button("Simulate sign-in")
        XCTAssertTrue(app.switches["AI help"].firstMatch.waitForExistence(timeout: 7))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.checkPractice(learning: true, cues: ["lowercase", "Arabizi"])
    }

    func testPersonalPractice() {
        openGuestHandoff()
        button("first.signIn.apple")
        finishCopyDemo()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let ai = app.switches["AI help"].firstMatch
        XCTAssertTrue(ai.waitForExistence(timeout: 5))
        XCTAssertEqual(ai.value as? String, "1")
        button("Home")
        tap("My Bubbleprint")
        let forget = app.buttons["Forget my Bubbleprint"].firstMatch
        XCTAssertTrue(forget.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '7abibi'")).firstMatch.exists)
        if !forget.isHittable { app.swipeUp() }
        forget.tap()
        XCTAssertTrue(forget.waitForNonExistence(timeout: 4))
        button("Undo")
        XCTAssertTrue(forget.waitForExistence(timeout: 4))
        forget.tap()
        XCTAssertTrue(forget.waitForNonExistence(timeout: 4))
        app.checkPractice(learning: true, cues: [])
    }

    func testOwnWordingIsOptionalAndExplicit() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "examples-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true, entry: "voice")
        let prompt = app.staticTexts["What would you text back?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        let field = app.descendants(matching: .any)["voice.examples"].firstMatch
        field.tap()
        field.typeText("one drink w lina")
        XCTAssertTrue(app.buttons["Save examples"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save examples"].exists)
        field.tap()
        field.typeText("just one then home")
        tap("Save examples")
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "just one then home")
    }

    func testDeletedExamplesStayDeletedWhenGoingBack() {
        // Use an isolated profile that persists. The freshsetup fixture
        // deliberately resets preferences on every launch.
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "examples-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true, entry: "voice")
        let prompt = app.staticTexts["What would you text back?"]
        let field = app.descendants(matching: .any)["voice.examples"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        field.tap()
        let old = "just one then home"
        field.typeText(old)
        tap("Save examples")
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))

        tap("Learning controls")
        tap("Privacy and data")
        let link = app.buttons["My Bubbleprint"]
        for _ in 0..<5 where !link.exists || !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 4))
        link.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, old)
        tap("Delete my examples")
        tap("Keep examples")
        XCTAssertEqual(field.value as? String, old)
        tap("Delete my examples")
        tap("Delete examples")
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))

        // Privacy must return to the existing editor. A single Back now
        // reaches Home instead of revealing a stale instance underneath.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout: 4))
        app.terminate()
        app.launch()
        XCTAssertTrue(prompt.waitForExistence(timeout: 4))
        if !field.isHittable { app.swipeUp() }
        field.tap()
        field.typeText("maybe later")
        XCTAssertTrue(app.buttons["Save examples"].waitForExistence(timeout: 4))
        let save = app.buttons["Save examples"]
        XCTAssertTrue(save.isHittable)
        XCTAssertTrue(field.isHittable)
        XCTAssertLessThanOrEqual(field.frame.maxY, save.frame.minY)
        let disclosure = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved examples can go to AI'")).firstMatch
        XCTAssertTrue(disclosure.exists)
        XCTAssertLessThanOrEqual(disclosure.frame.maxY, field.frame.minY)
        tap("Save examples")
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "maybe later")
    }

    func testFirstShareBeforeSetup() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "firstshare-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["SETUP_FIXTURE"] = "missing"
        launch(false)
        XCTAssertTrue(app.buttons["Screenshot ready"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["maya.start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Private contact"].exists)
        XCTAssertFalse(app.staticTexts["Coffee at six?"].exists)
        shot("FirstShare")
        tap("Screenshot ready")
        tap("Review screenshot")
        XCTAssertTrue(app.staticTexts["Reply to “Coffee at six?”"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Draft a request for a group"].exists)
        tap("Finish review")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'sign in and share'")).firstMatch.waitForExistence(timeout: 4))
        shot("FirstShareOffline")
        tap("Continue setup")
        XCTAssertTrue(app.staticTexts["Add the keyboard."].waitForExistence(timeout: 5))
        tap("Screenshot ready")
        tap("Discard capture")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Add the keyboard."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Screenshot ready"].exists)
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
    }

    // Replaying practice needs live replies. Without them, say so and point to
    // Account instead of opening a chat with prewritten replies.
    func testReplayPracticeWithoutLiveRepliesPointsToAccount() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "saved-end-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true)
        tap("My Bubbleprint")
        XCTAssertTrue(app.staticTexts["Live replies are off"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["maya.message"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Account & plan"].exists)
    }

    func testKeyboardSignOutClosesSavedConversation() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "saved-end-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true, entry: "voice")
        tap("Saved conversations")
        let previews = app.buttons["Show last messages"]
        XCTAssertTrue(previews.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'I got the job'")).firstMatch.exists)
        previews.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'I got the job'")).firstMatch.waitForExistence(timeout: 4))
        tap("Morgan")
        let privateLine = app.staticTexts["I got the job"]
        XCTAssertTrue(privateLine.waitForExistence(timeout:5))
        let field = app.descendants(matching:.any)["saved.message"].firstMatch
        field.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout:5))
        XCTAssertFalse(privateLine.exists)
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout:5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'People'")).firstMatch.exists)
        button("Account and plan")
        expandAccountPrivacy()
        tap("How your data is used")
        let manage = app.buttons["Manage saved conversations"]
        for _ in 0..<6 where !manage.exists || !manage.isHittable { app.swipeUp() }
        tap("Manage saved conversations")
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS 'Morgan'")).firstMatch.exists)
    }

    func testKeyboardSignOutClosesPersonalExamples() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "saved-end-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true, entry: "voice")
        tap("Morgan")
        let field = app.descendants(matching:.any)["Something you’d say to Morgan"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:5))
        field.tap()
        XCTAssertTrue(field.waitForNonExistence(timeout:5))
        XCTAssertFalse(app.buttons["Add example"].exists)
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout:5))
    }

    func testLongSavedMessageKeepsItsEnding() {
        let id = UUID().uuidString
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "messages-" + id.lowercased() + ".invalid"
        app.launchEnvironment["LONG_CHAT_ID"] = id
        app.launchEnvironment["LONG_DRAFT"] = "1"
        func openChat() {
            launch(true, entry: "voice")
            tap("Saved conversations")
            tap("Weekend " + id.prefix(6))
        }
        openChat()
        let field = app.descendants(matching:.any)["saved.message"].firstMatch
        let warning = app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH 'This message is too long'")).firstMatch
        let save = app.buttons["Save message"]
        XCTAssertTrue(warning.waitForExistence(timeout:5))
        XCTAssertFalse(save.isEnabled)
        field.tap()
        let delete = app.keyboards.keys["delete"]
        XCTAssertTrue(delete.waitForExistence(timeout:5))
        // The first tap can focus the scrolling field with the caret at offset zero.
        field.coordinate(withNormalizedOffset:CGVector(dx:0.65,dy:0.35)).tap()
        delete.tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout:5))
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let ending = app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Friday 8pm'")).firstMatch
        XCTAssertTrue(ending.waitForExistence(timeout:5))
        app.terminate()
        app.launchEnvironment["LONG_DRAFT"] = "0"
        openChat()
        XCTAssertTrue(ending.waitForExistence(timeout:5))
        XCTAssertEqual(ending.label.count,6_000)
        XCTAssertFalse(save.isEnabled)
    }

    func testHome() {
        launch(true)
        shot("Home")
        tap("What it can do")
        XCTAssertTrue(app.staticTexts["Help as you type."].waitForExistence(timeout: 5))
        shot("HowTo")
        app.terminate()
        launch(true, entry: "capture")
        tap("Try a sample")
        XCTAssertTrue(app.buttons["Use this context"].waitForExistence(timeout: 5))
        shot("Review")
        tap("Use this context")
        XCTAssertTrue(app.staticTexts["should I invite jake?"].waitForExistence(timeout: 4))
        tap("Done")
    }
    func testPeopleForgetOnlySelectedNamesakeAndUndo() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "namesakes-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["SEED_NAMESAKES"] = "1"
        launch(true)
        app.launchEnvironment["SEED_NAMESAKES"] = nil
        tap("People")
        let previews = app.buttons["Show last messages"]
        let contract = app.buttons.matching(NSPredicate(format: "label CONTAINS 'contract arrive'")).firstMatch
        func forgetContract() {
            XCTAssertTrue(previews.waitForExistence(timeout: 5))
            XCTAssertFalse(contract.exists)
            previews.tap()
            XCTAssertTrue(contract.waitForExistence(timeout: 4))
            contract.tap()
            tap("Forget Alex")
        }
        forgetContract()
        tap("Undo")
        forgetContract()
        XCTAssertTrue(app.staticTexts["Alex forgotten."].waitForExistence(timeout: 4))
        XCTAssertFalse(previews.exists)
        launch(true, entry: "voice")
        tap("Show last messages")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'rehearsing'")).firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(contract.exists)
    }

    func testWordingStaysWithOneOfTwoChatsNamedAlex() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "namesakes-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["SEED_NAMESAKES"] = "1"
        let line = "yess bring the guitar"
        let example = app.staticTexts[line]
        let forget = app.buttons["Forget example " + line]
        func openChat(_ clue: String) {
            launch(true, entry: "voice")
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Alex' AND label CONTAINS %@", clue)).firstMatch.exists)
            tap("Show last messages")
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Alex' AND label CONTAINS %@", clue)).firstMatch
            if !row.waitForExistence(timeout: 3) || !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.waitForExistence(timeout: 4))
            row.tap()
            XCTAssertTrue(app.buttons["Add example"].waitForExistence(timeout: 4))
        }

        openChat("rehearsing")
        app.launchEnvironment["SEED_NAMESAKES"] = nil
        let input = app.descendants(matching: .any)["Something you’d say to Alex"].firstMatch
        input.tap()
        input.typeText(line)
        app.buttons["Add example"].tap()
        XCTAssertTrue(example.waitForExistence(timeout: 4))
        app.terminate()

        openChat("contract")
        XCTAssertFalse(example.exists)
        XCTAssertFalse(forget.exists)
        app.terminate()

        openChat("rehearsing")
        XCTAssertTrue(forget.waitForExistence(timeout: 4))
        shot("PerPerson")
        forget.tap()
        XCTAssertTrue(example.waitForNonExistence(timeout: 4))
        app.terminate()
        openChat("rehearsing")
        XCTAssertFalse(example.exists)
        XCTAssertFalse(forget.exists)
    }

    func testHostedAccountUnavailable() {
        launch(true, entry: "settings")
        XCTAssertTrue(app.switches["Help when I copy or pause a draft"].firstMatch.waitForExistence(timeout: 4))
        shot("Settings")
        app.navigationBars.buttons.firstMatch.tap()
        button("Account and plan")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'configured in this build'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        XCTAssertFalse(app.buttons["Subscribe"].exists)
        shot("OfflineAccount")
    }
}
