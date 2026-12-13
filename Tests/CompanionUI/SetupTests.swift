import XCTest

/// The host uses local receipt fixtures instead of system permissions and
/// a real keyboard. No system Settings, clipboard or personal photos in CI.
@MainActor final class SetupTests: XCTestCase {
    let app = XCUIApplication()

    private func start(_ fixture: String, largerText: Bool = false) {
        continueAfterFailure = false
        let trial = UUID().uuidString.lowercased()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + trial + ".invalid"
        app.launchEnvironment["SETUP_FIXTURE"] = fixture
        app.launchEnvironment["SETUP_TRIAL"] = trial
        app.launchArguments = ["-companionSeenDemo", "YES", "-onboardingSetupActive", "NO"]
        if largerText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        }
        app.launch()
    }

    private func tap(_ text: String) {
        let button = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), text)
        button.tap()
    }

    private func see(_ text: String) {
        // The identifier subscript rejects disclosures over 128 characters.
        let match = app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 5), text)
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSettingsReturnAloneDoesNotVerifyInstallation() {
        start("missing")
        tap("Finish setup")
        see("Keyboard not confirmed yet")
        tap("Open Settings")
        see("We’ll confirm when you open NextBubble in the practice field.")
        XCTAssertFalse(app.buttons["Continue"].exists)
        shot("Setup1Return")
        tap("I added NextBubble")
        see("Turn on Full Access")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Back")
        see("Keyboard not confirmed yet")
        tap("Back")
    }

    func testAddedWithoutAccessCanDeferButDoesNotPass() {
        start("added")
        tap("Finish setup")
        see("Turn on Full Access")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Skip for now")
        app.textFields["Practice typing"].tap()
        see("Waiting for NextBubble with Full Access…")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Skip for now")
        see("Pin NextBubble to your share sheet")
        tap("Skip for now")
        tap("Only when I tap")
        tap("Continue")
        tap("Not now, keep practising offline")
        XCTAssertEqual(app.buttons["Full Access checked"].value as? String, "Pending")
        XCTAssertEqual(app.buttons["Share sheet practised"].value as? String, "Pending")
        tap("Start chatting")
        tap("Finish setup")
        see("Turn on Full Access")
        tap("Back")
        tap("Back")
    }

    func testBackFollowsSkippedStepsAndChecklistPrerequisites() {
        start("added")
        tap("Finish setup")
        tap("Skip for now")
        tap("Skip for now")
        see("Pin NextBubble to your share sheet")
        tap("Back")
        see("Switch to NextBubble")
        XCTAssertFalse(app.staticTexts["Make it automatic"].exists)
        tap("Skip for now")
        tap("Skip for now")
        tap("Only when I tap")
        tap("Continue")
        tap("Not now, keep practising offline")
        tap("Paste allowed")
        see("Turn on Full Access")
        tap("Back")
        see("You’re almost there.")
        XCTAssertEqual(app.buttons["Paste allowed"].value as? String, "Pending")
        tap("Share sheet practised")
        see("Pin NextBubble to your share sheet")
        tap("Back")
        see("You’re almost there.")
    }

    func testDeniedPasteNeedsANewReceiptBeforeAllow() {
        start("retryPaste")
        tap("Finish setup")
        see("Let NextBubble read what you copy")
        tap("Copy message")
        let help = app.buttons["Paste didn’t work?"]
        XCTAssertTrue(help.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(help.frame.height, 44)
        help.tap()
        see("Try the practice paste again")
        XCTAssertFalse(app.buttons["Continue"].exists)
        shot("SetupPasteHelp")
        tap("Open Settings")
        XCTAssertTrue(app.buttons["Open Settings again"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Copy and try again")
        see("Practice message read by NextBubble.")
        tap("Stop iOS asking every time")
        see("Make it automatic")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Open Settings")
        tap("I chose Allow")
        tap("Continue")
        see("Pin NextBubble to your share sheet")
    }

    func testLeavingPasteHelpResumesAtSampleWithLargerText() {
        start("retryPaste", largerText: true)
        tap("Finish setup")
        tap("Copy message")
        tap("Paste didn’t work?")
        see("Try the practice paste again")
        tap("Open Settings")
        XCTAssertTrue(app.buttons["Open Settings again"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-companionSeenDemo", "YES",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        app.launch()
        see("Let NextBubble read what you copy")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        XCTAssertFalse(app.buttons["Copy again"].exists)
        tap("Copy message")
        see("Practice message read by NextBubble.")
        tap("Stop iOS asking every time")
        see("Make it automatic")
        XCTAssertFalse(app.buttons["Continue"].exists)
    }

    func testFinishingSkippedPermissionReturnsToChecklist() {
        start("interactive")
        tap("Finish setup")
        tap("Open Settings")
        tap("Continue")
        tap("Open Settings")
        tap("Check on the next step")
        app.textFields["Practice typing"].tap()
        tap("Continue")
        tap("Copy message")
        tap("Stop iOS asking every time")
        tap("Skip for now")
        tap("Take a practice screenshot")
        tap("Continue")
        tap("Only when I tap")
        tap("Continue")
        tap("Not now, keep practising offline")
        XCTAssertEqual(app.buttons["Paste allowed"].value as? String, "Pending")
        XCTAssertEqual(app.buttons["Share sheet practised"].value as? String, "Checked")
        tap("Paste allowed")
        see("Make it automatic")
        tap("Open Settings")
        tap("I chose Allow")
        tap("Continue")
        see("You’re almost there.")
        XCTAssertEqual(app.buttons["Paste allowed"].value as? String, "Checked")
        XCTAssertEqual(app.buttons["Offline practice (connect later)"].value as? String, "Pending")
        tap("Start chatting")
        tap("Finish setup")
        see("Turn on live replies")
    }

    func testGuidedSetupAndResume() {
        start("interactive")
        tap("Finish setup")
        see("Add NextBubble to your keyboards")
        shot("Setup1")
        tap("Open Settings")
        see("NextBubble is added")
        tap("Continue")
        see("Turn on Full Access")
        shot("Setup2")
        tap("Open Settings")
        tap("Check on the next step")
        see("Switch to NextBubble")
        shot("Setup3")
        app.textFields["Practice typing"].tap()
        see("You’re on NextBubble. That’s how you’ll switch in any app.")
        tap("Continue")
        see("Let NextBubble read what you copy")
        shot("Setup4")
        tap("Copy message")
        see("Practice message read by NextBubble.")
        tap("Stop iOS asking every time")
        see("Make it automatic")
        shot("Setup4Allow")
        // The keyboard read a sample. That cannot prove permanent permission.
        app.terminate()
        app.launchArguments = ["-companionSeenDemo", "YES"]
        app.launch()
        see("Make it automatic")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Open Settings")
        tap("I chose Allow")
        tap("Continue")
        see("Pin NextBubble to your share sheet")
        shot("Setup5")
        tap("Take a practice screenshot")
        see("4 messages read on your iPhone. You’ve practised sharing.")
        tap("Continue")
        see("When should I help?")
        shot("SetupMode")
        tap("Only when I tap")
        tap("Continue")
        see("Turn on live replies")
        shot("SetupSignIn")
        connect(automatic: false)
        app.navigationBars.buttons.firstMatch.tap()
        see("You’re ready.")
        shot("SetupReady")
        tap("Start chatting")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Replay the tour'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Finish setup'")).firstMatch.exists)
    }

    func testAutomaticChoiceStillNeedsConsent() {
        start("shared")
        tap("Finish setup")
        see("When should I help?")
        tap("When I copy")
        tap("Continue")
        connect(automatic: true)
        app.navigationBars.buttons.firstMatch.tap()
        see("You’re ready.")
        see("Open any chat, switch to NextBubble and copy a message. That’s all it takes.")
    }

    func testLeavingConsentDropsTheProposedMode() {
        start("shared")
        tap("Finish setup")
        tap("When I copy")
        tap("Continue")
        tap("Sign in with Apple")
        tap("Simulate sign-in")
        let disclosure = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'automatically send new copies'")).firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        tap("Allow live replies")
        see("You’ll choose when to get suggestions before live replies turn on.")
        XCTAssertFalse(disclosure.exists)
        let consent = app.switches["Allow live replies"].firstMatch
        XCTAssertEqual(consent.value as? String, "0")
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.alerts.buttons["Only when I tap"].waitForExistence(timeout: 4))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertEqual(consent.value as? String, "0")
    }

    private func connect(automatic: Bool) {
        see("With your permission, our service sends text to OpenAI. Automatic mode can include new copies and paused drafts in another language.")
        tap("Sign in with Apple")
        tap("Simulate sign-in")
        let consent = app.switches["Allow live replies"].firstMatch
        XCTAssertTrue(consent.waitForExistence(timeout: 6))
        XCTAssertEqual(consent.value as? String, "0")
        let copy = automatic ? "new copies" : "Only text you ask the keyboard to use"
        let disclosure = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", copy)).firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 4), "Show the chosen sharing mode before consent")
        XCTAssertFalse(disclosure.label.contains("highlighted text"))
        XCTAssertFalse(disclosure.label.contains("clear screenshots"))
        consent.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: consent)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        XCTAssertFalse(app.alerts.firstMatch.exists, "Do not repeat the setup choice")
        XCTAssertTrue(disclosure.exists)
    }

    func testPracticeNeedsAnActualShare() {
        start("allowed")
        tap("Finish setup")
        tap("Take a practice screenshot")
        see("Waiting for the practice chat…")
        XCTAssertFalse(app.buttons["Continue"].exists)
        shot("PracticeShare")
    }

    func testReadyHasNoSetupReminder() {
        start("ready")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Replay the tour'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Finish setup'")).firstMatch.exists)
    }
}
