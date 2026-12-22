import XCTest

/// Each run has an independent offline and account namespace. Only the simulator
/// host can seed a chapter or issue synthetic Apple and keyboard receipts.
final class SetupTests: FirstRunCase {
    private func live(_ fixture: String = "interactive") {
        start(fixture, from: .live)
        focusLive()
        XCTAssertFalse(app.buttons["Turn on"].exists)
    }

    private func finishCopy() {
        tryCopy()
        tap("Later")
        tap("Done")
        button("Account and plan")
    }

    private func verifyHelp(_ on: Bool, line: UInt = #line) {
        let control = app.switches["AI help"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 7), line: line)
        let check = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", on ? "1" : "0"), object: control)
        XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 5), .completed, line: line)
    }

    func testSettingsReturnAloneDoesNotVerifyInstallation() {
        start("missing", from: .keyboard)
        tap("Open Settings")
        focusLive()
        see("Hold the globe. Pick NextBubble.")
        button("Check Full Access")
        shot("Unverified")
        XCTAssertFalse(app.buttons["Turn on"].exists)
        XCTAssertFalse(app.buttons["live.send"].exists)
    }

    func testAddedWithoutAccessCanDeferButDoesNotPass() {
        start("added", from: .live)
        focusLive()
        tap("Later")
        tap("first.signIn.later")
        finishCopy()
        see("Full Access is off, so it can only type.")
        button("Open Settings")
        XCTAssertFalse(app.staticTexts["All set."].exists)
    }

    func testBackFollowsSkippedStepsAndChecklistPrerequisites() {
        start("added", from: .live)
        focusLive()
        tap("Check Full Access")
        see("Add the keyboard.")
        tap("Open Settings")
        see("Back to Maya. Tap the message box.")
        XCTAssertFalse(app.buttons["Turn on"].exists)
        XCTAssertFalse(app.buttons["live.send"].exists)
    }

    func testCrossAppPasteFailureAndMissingSettingDoNotCompletePermission() {
        start("paste", from: .paste)
        tryCopy()
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        tap("Check paste")
        see("Copy only the word popcorn and allow paste.")
        button("setup.pasteOnce")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        shot("PasteDenied")
    }

    func testSuccessfulPasteNeedsSettingsConfirmation() {
        start("switched", from: .paste)
        tryCopy()
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        tap("Check paste")
        button("Later")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        tap("Open Settings")
        tap("I chose Allow")
        see("You’re ready.")
    }

    func testTaggedSampleCannotServeAsCrossAppConfirmation() {
        start("interactive", from: .paste)
        tryCopy()
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        tap("Check paste")
        see("Copy only the word popcorn and allow paste.")
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        tap("Later")
        tap("Done")
        see("Add the keyboard.")
    }

    func testReplayReturnsToPasteInsteadOfHome() {
        start("switched", from: .paste)
        tryCopy()
        app.terminate()
        let trial = app.launchEnvironment["SETUP_TRIAL"]!
        app.launchArguments = ["-firstRun.v2.\(trial).done", "YES", "-onboardingSetupActive", "NO"]
        app.launch()
        button("Check paste")
        XCTAssertFalse(app.buttons["maya.start"].exists)
        XCTAssertFalse(app.buttons["Account and plan"].exists)
    }

    func testLeavingPasteHelpResumesAtCheckWithLargerText() {
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        start("paste", from: .paste)
        tryCopy()
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        button("Check paste")
        app.terminate()
        app.launch()
        button("Check paste")
        XCTAssertFalse(app.staticTexts["Welcome back."].exists)
        XCTAssertFalse(app.buttons["paste.copy"].exists)
        XCTAssertFalse(app.buttons["I chose Allow"].exists)
        XCTAssertFalse(app.buttons["paste.insert"].exists)
    }

    func testOfflineMaybePreservesUncertaintyAndNeverOverwritesAnEdit() {
        live()
        see("Try “yes”, “no” or “maybe”.")
        type("maybe", into: "live.field")
        let sample = button("live.suggestion")
        XCTAssertTrue(sample.label.contains("EXAMPLE REPLY"))
        XCTAssertTrue(sample.label.contains("Maybe, what time on Saturday?"))
        let field = app.descendants(matching: .any)["live.field"].firstMatch
        field.typeText(" not")
        XCTAssertTrue(sample.waitForNonExistence(timeout: 2))
        XCTAssertFalse(sample.waitForExistence(timeout: 1))
        XCTAssertEqual((field.value as? String)?.lowercased(), "maybe not")
        tap("live.send")
        see("You wrote your own reply.")
        see("ok got it!")
    }

    func testOfflineNoDoesNotBecomeAPlan() {
        live()
        type("no", into: "live.field")
        tap("live.suggestion")
        tap("live.send")
        see("No, I can’t make it Saturday.")
        see("ok got it!")
    }

    func testDraftCanBeEditedBeforeSend() {
        live()
        type("yeah", into: "live.field")
        tap("live.suggestion")
        see("In the box. Nothing sent.")
        XCTAssertFalse(app.buttons["Next"].exists)
        let field = app.descendants(matching: .any)["live.field"].firstMatch
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        field.typeText(" btw")
        let edited = field.value as? String ?? ""
        XCTAssertTrue(edited.contains("btw"))
        tap("live.send")
        see(edited)
        see("That’s live help.")
    }

    func testGuidedSetupAndResume() {
        start(from: .keyboard)
        tap("Open Settings")
        focusLive()
        XCTAssertFalse(app.buttons["Turn on"].exists)
        app.terminate()
        app.launch()
        see("Welcome back.")
        tap("maya.start")
        XCTAssertFalse(app.buttons["live.send"].exists)
        focusLive()
        type("yeah", into: "live.field")
        tap("live.suggestion")
        tap("live.send")
        tap("Next")
        tap("first.signIn.later")
        tryCopy()
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        tap("Check paste")
        tap("Open Settings")
        tap("I chose Allow")
        tap("Done")
        see("Sign in to keep your daily AI help.")
        XCTAssertFalse(app.buttons["maya.start"].exists)
    }

    func testSkippingWelcomeExplainsSharingBeforeSignIn() {
        start()
        tap("tour.skip")
        tap("Account and plan")
        XCTAssertTrue(app.staticTexts["account.aiNotice"].firstMatch.waitForExistence(timeout: 5))
        tap("Simulate sign-in")
        verifyHelp(true)
    }

    func testAgreementTurnsOnLearningAfterSignIn() {
        live()
        type("yeah", into: "live.field")
        tap("live.send")
        tap("Next")
        tap("first.signIn.apple")
        finishCopy()
        tap("Account and plan")
        verifyHelp(true)
        tap("Home")
        openFeature("My Bubbleprint")
        let learning = app.switches["style.learning"].firstMatch
        XCTAssertTrue(learning.waitForExistence(timeout: 5))
        XCTAssertEqual(learning.value as? String, "1")
    }

    func testWelcomeAgreementSurvivesBriefRelaunch() {
        live()
        type("yeah", into: "live.field")
        tap("live.send")
        tap("Next")
        button("first.signIn.apple")
        app.terminate()
        app.launch()
        tap("maya.start")
        tap("first.signIn.apple")
        finishCopy()
        tap("Account and plan")
        verifyHelp(true)
    }

    func testAgreementOnlyAppearsBeforeFirstSend() {
        start()
        see("maya.agreement")
        tap("maya.start")
        XCTAssertFalse(app.staticTexts["maya.agreement"].exists)
        XCTAssertFalse(app.staticTexts["maya.disclosure"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testTurningHelpBackOnNeedsNoDialog() {
        start("interactive", from: .save)
        tap("first.signIn.apple")
        finishCopy()
        tap("Account and plan")
        verifyHelp(true)
        let control = app.switches["AI help"].firstMatch
        for expected in [false, true] {
            control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            verifyHelp(expected)
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
    }

    func testSignInAfterPracticePreservesChoice() {
        start()
        practice()
        tap("maya.learn")
        tap("Open Settings")
        focusLive()
        type("yeah", into: "live.field")
        tap("live.send")
        tap("Next")
        tap("first.signIn.apple")
        finishCopy()
        XCTAssertFalse(app.alerts.firstMatch.exists)
        openFeature("My Bubbleprint")
        XCTAssertTrue(app.switches["style.learning"].firstMatch.waitForExistence(timeout: 5))
        app.checkPractice(learning: true, cues: ["lowercase"])
    }

    func testReadyHasNoSetupReminder() {
        start("ready", from: .ready)
        tap("Done")
        button("Account and plan")
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        XCTAssertFalse(app.buttons["Finish setup"].exists)
        XCTAssertFalse(app.buttons["What it needs"].exists)
    }

    func testReadyCanReachAccountAndReplayWithoutChangingCompletion() {
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        start("ready")
        tap("tour.skip")
        shot("ReadyHome")
        openFeature("Keyboard setup")
        see("What it needs")
        openFeature("Review setup")
        see("Add the keyboard.")
        tap("setup.close")
        button("Account and plan")
        app.terminate()
        app.launch()
        button("Account and plan")
    }

    func testCopyMeaningShownBeforeInsert() {
        start("switched", from: .paste)
        XCTAssertFalse(app.buttons["paste.insert"].exists)
        button("paste.message").press(forDuration: 0.6)
        tap("paste.copy")
        see("Does Saturday at 8 work for you?")
        XCTAssertFalse(app.buttons["Next"].exists)
        tap("paste.next")
        XCTAssertTrue(button("paste.insert").label.contains("8:30"))
        tap("paste.next")
        XCTAssertTrue(button("paste.insert").label.contains("turno"))
        tap("paste.insert")
        XCTAssertFalse(app.buttons["paste.insert"].exists)
        type(" :) ", into: "paste.draft")
        tap("paste.send")
        let sent = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "deja que mire mi turno primero", ":)")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        button("Next")
    }
}
