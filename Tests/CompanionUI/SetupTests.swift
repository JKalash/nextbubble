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
        see("We’ll confirm Full Access when you open the keyboard.")
        XCTAssertFalse(app.buttons["Continue"].exists)
        shot("Setup1Return")
        tap("Try the keyboard")
        see("Switch to NextBubble")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Back")
        see("Keyboard not confirmed yet")
        tap("Back")
    }

    func testAddedWithoutAccessCanDeferButDoesNotPass() {
        start("added")
        tap("Finish setup")
        see("Keyboard added. We’ll check Full Access next.")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Already set up? Try the keyboard")
        app.textFields["Practice typing"].tap()
        see("Waiting for NextBubble with Full Access…")
        see("Still seeing Apple’s keys? Tap the globe once to switch, or hold it and choose NextBubble again.")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Skip for now")
        see("When should I help?")
        tap("Only when I tap")
        tap("Continue")
        tap("Not now, keep practising offline")
        XCTAssertEqual(app.buttons["Full Access checked"].value as? String, "Pending")
        XCTAssertFalse(app.buttons["Share sheet practised"].exists)
        tap("Start chatting")
        tap("Finish setup")
        see("Keyboard added. We’ll check Full Access next.")
        tap("Back")
    }

    func testBackFollowsSkippedStepsAndChecklistPrerequisites() {
        start("added")
        tap("Finish setup")
        tap("Already set up? Try the keyboard")
        tap("Skip for now")
        see("When should I help?")
        tap("Back")
        see("Switch to NextBubble")
        XCTAssertFalse(app.staticTexts["Allow paste from other apps"].exists)
        tap("Skip for now")
        tap("Only when I tap")
        tap("Continue")
        tap("Not now, keep practising offline")
        tap("Paste allowed")
        see("Keyboard added. We’ll check Full Access next.")
        tap("Back")
        see("You’re almost there.")
        XCTAssertEqual(app.buttons["Paste allowed"].value as? String, "Pending")
        tap("Practise screenshot sharing")
        see("Pin NextBubble to your share sheet")
        shot("Setup5")
        tap("Back")
        see("You’re almost there.")
    }

    func testCrossAppPasteFailureAndMissingSettingDoNotCompletePermission() {
        start("paste")
        tap("Finish setup")
        tap("Check paste")
        see("Couldn’t read “popcorn”. Copy just that word, or tap Paste below to try once.")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        tap("Open Settings")
        tap("I can’t find Paste from Other Apps")
        XCTAssertTrue(app.buttons["Check paste"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        XCTAssertFalse(app.buttons["Continue"].exists)
    }

    func testMissingSettingAfterSuccessfulPasteAllowsAnotherCheck() {
        start("interactive")
        tap("Finish setup")
        tap("Open Settings")
        tap("Try the keyboard")
        app.textFields["Practice typing"].tap()
        tap("Continue")
        tap("Check paste")
        see("Read “popcorn”. This confirms one paste only.")
        tap("Open Settings")
        tap("I can’t find Paste from Other Apps")
        tap("Check paste")
        see("Read “popcorn”. This confirms one paste only.")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Open Settings")
        tap("I chose Allow")
        see("You confirmed Allow in Settings.")
    }

    func testDeniedPasteNeedsANewReceiptBeforeAllow() {
        start("retryPaste")
        tap("Finish setup")
        see("Paste a practice message")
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
        tap("Try a copy from another app")
        see("Allow paste from other apps")
        XCTAssertFalse(app.buttons["Continue"].exists)
        tap("Check paste")
        tap("Open Settings")
        tap("I chose Allow")
        tap("Continue")
        see("When should I help?")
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
        see("Paste a practice message")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        XCTAssertFalse(app.buttons["Copy again"].exists)
        tap("Copy message")
        see("Practice message read by NextBubble.")
        tap("Try a copy from another app")
        see("Allow paste from other apps")
        XCTAssertFalse(app.buttons["Continue"].exists)
    }

    func testFinishingSkippedPermissionReturnsToChecklist() {
        start("interactive")
        tap("Finish setup")
        tap("Open Settings")
        tap("Try the keyboard")
        app.textFields["Practice typing"].tap()
        tap("Continue")
        tap("Copy message")
        tap("Try a copy from another app")
        tap("Skip for now")
        tap("Take a practice screenshot")
        tap("Continue")
        tap("Only when I tap")
        tap("Continue")
        tap("Not now, keep practising offline")
        XCTAssertEqual(app.buttons["Paste allowed"].value as? String, "Pending")
        XCTAssertTrue(app.buttons["Review screenshot sharing"].exists)
        tap("Paste allowed")
        see("Allow paste from other apps")
        tap("Check paste")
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
        see("1 of 4")
        shot("Setup1")
        tap("Open Settings")
        see("We’ll confirm Full Access when you open the keyboard.")
        shot("Setup2")
        tap("Try the keyboard")
        see("Switch to NextBubble")
        see("2 of 4")
        shot("Setup3")
        app.textFields["Practice typing"].tap()
        see("NextBubble is open with Full Access.")
        tap("Continue")
        see("Paste a practice message")
        see("3 of 4")
        shot("Setup4")
        tap("Check paste")
        see("Allow paste from other apps")
        see("3 of 4")
        see("Read “popcorn”. This confirms one paste only.")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        shot("Setup4Allow")
        // A successful external paste cannot prove permanent permission.
        app.terminate()
        app.launchArguments = ["-companionSeenDemo", "YES"]
        app.launch()
        see("Allow paste from other apps")
        XCTAssertFalse(app.buttons["Continue"].exists)
        see("Read “popcorn”. This confirms one paste only.")
        tap("Open Settings")
        tap("I chose Allow")
        tap("Continue")
        see("When should I help?")
        see("4 of 4")
        shot("SetupMode")
        tap("Only when I tap")
        tap("Continue")
        see("Turn on live replies")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "10 replies, 2 second opinions and 40 translations")).firstMatch.waitForExistence(timeout: 5))
        shot("SetupSignIn")
        connect(automatic: false)
        app.navigationBars.buttons.firstMatch.tap()
        see("You’re ready.")
        XCTAssertTrue(app.buttons["Practise screenshot sharing (optional)"].exists)
        shot("SetupReady")
        tap("Start chatting")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'What it knows'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Finish setup'")).firstMatch.exists)
    }

    private func openRecommendedPermissions() {
        start("shared")
        tap("Finish setup")
        see("When should I help?")
        shot("RecommendedMode")
        tap("Continue")
        tap("Sign in with Apple")
        tap("Simulate sign-in")
        XCTAssertTrue(app.buttons["Allow all"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.switches["Allow live replies"].exists)
        shot("SetupPermissionChoice")
    }

    func testKeepLiveOffCancelsAllProposal() {
        openRecommendedPermissions()
        tap("Keep live replies off")
        let live = app.switches["Allow live replies"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 5))
        XCTAssertEqual(live.value as? String, "0")
        XCTAssertFalse(app.buttons["Allow all"].exists)
        see("You’ll choose when to get suggestions before live replies turn on.")
    }

    func testAllowAllAfterSignIn() {
        openRecommendedPermissions()
        tap("Allow all")
        let live = app.switches["Allow live replies"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 5))
        XCTAssertEqual(live.value as? String, "1")
        let sources = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'new copies' AND label CONTAINS 'clear screenshots' AND label CONTAINS 'highlighted text'")).firstMatch
        XCTAssertTrue(sources.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        see("You’re ready.")
        tap("Start chatting")
        tap("What it does")
        for label in ["Help when I copy or pause a draft", "Use clear screenshots without review", "Help with highlighted text"] {
            let item = app.switches[label].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), label)
            XCTAssertEqual(item.value as? String, "1", label)
        }
        for key in ["voice.edits", "voice.learning"] {
            let item = app.switches[key].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            XCTAssertEqual(item.value as? String, "1")
        }
    }

    func testIndividualChoicesAllowManualWithoutLearning() {
        openRecommendedPermissions()
        tap("Choose individually")
        tap("Use my choices")
        see("Only text you ask the keyboard to use goes to OpenAI.")
        app.navigationBars.buttons.firstMatch.tap()
        see("You’re ready.")
        tap("Start chatting")
        tap("What it does")
        XCTAssertEqual(app.switches["Help when I copy or pause a draft"].firstMatch.value as? String, "0")
        XCTAssertTrue(app.switches["voice.edits"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["voice.edits"].firstMatch.value as? String, "0")
        XCTAssertEqual(app.switches["voice.learning"].firstMatch.value as? String, "0")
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
        see("When should I help?")
        tap("Take a practice screenshot")
        see("Waiting for the practice chat…")
        XCTAssertFalse(app.buttons["Continue"].exists)
        shot("PracticeShare")
    }

    func testReadyHasNoSetupReminder() {
        start("ready")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'What it knows'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Finish setup'")).firstMatch.exists)
    }

    func testReadyShowsChecksWithoutRepeatingSetup() {
        start("ready", largerText: true)
        see("Ready to try in a chat.")
        XCTAssertFalse(app.buttons["Settings"].exists)
        shot("ReadyHome")
        tap("What it needs")
        XCTAssertTrue(app.buttons["Review setup"].waitForExistence(timeout: 4))
        let version = app.staticTexts["needs.version"]
        XCTAssertTrue(version.waitForExistence(timeout: 4))
        XCTAssertTrue(version.label.range(of: #"^Version [0-9.]+ · Build [0-9.]+$"#, options: .regularExpression) != nil)
        shot("ReadyChecks")
        tap("Review setup")
        see("You’re ready.")
    }

    func testFindSwitchAndTrySingleLesson() {
        start("ready")
        tap("Find something")
        let search = app.textFields["Search controls and help"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        search.tap()
        search.typeText("highlight")
        shot("Finder")
        tap("Stop automatic help")
        XCTAssertTrue(app.switches["Help with highlighted text"].firstMatch.waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        tap("How do I")
        tap("Write in another language")
        let close = app.buttons["tour.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(app.buttons["Write in another language"].waitForExistence(timeout: 4))
    }
}
