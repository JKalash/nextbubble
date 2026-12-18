import XCTest

/// Each run has an independent offline and account namespace. Only the simulator
/// host can seed a chapter or issue synthetic Apple and keyboard receipts.
final class SetupTests: FirstRunCase {
    private func live(_ fixture: String = "interactive") {
        start(fixture, from: .live)
        focusLive()
        button("Turn on")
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
        tap("Turn on")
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
        tap("Turn on")
        type("no", into: "live.field")
        tap("live.suggestion")
        tap("live.send")
        see("No, I can’t make it Saturday.")
        see("ok got it!")
    }

    func testDraftCanBeEditedBeforeSend() {
        live()
        tap("Turn on")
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
        button("Turn on")
        app.terminate()
        app.launch()
        see("Welcome back.")
        tap("maya.start")
        XCTAssertFalse(app.buttons["live.send"].exists)
        focusLive()
        tap("Turn on")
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

    func testDecliningHelpKeepsAccountHelpOff() {
        live()
        tap("Not now")
        tap("first.signIn.apple")
        finishCopy()
        tap("Account and plan")
        verifyHelp(false)
    }

    func testAcceptingHelpDoesNotEnableLearningAfterSignIn() {
        live()
        tap("Turn on")
        type("yeah", into: "live.field")
        tap("live.send")
        tap("Next")
        tap("first.signIn.apple")
        finishCopy()
        tap("Account and plan")
        verifyHelp(true)
        openFeature("My Bubbleprint")
        let learning = app.switches.matching(NSPredicate(format: "label CONTAINS 'Learn from my activity'")).firstMatch
        XCTAssertTrue(learning.waitForExistence(timeout: 5))
        XCTAssertEqual(learning.value as? String, "0")
    }

    func testIndividualChoicesNeedExplicitConsentAfterRelaunch() {
        live()
        tap("Turn on")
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
        verifyHelp(false)
    }

    func testAutomaticChoiceStillNeedsConsent() {
        live("switched")
        see("live.disclosure")
        let field = app.descendants(matching: .any)["live.field"].firstMatch
        XCTAssertTrue(field.isEnabled)
        field.typeText("maybe later")
        XCTAssertEqual(field.value as? String, "maybe later")
        shot("LiveInline")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let disclosure = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'OpenAI' AND label CONTAINS 'selected text'")).firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["live.suggestion"].exists)
        XCTAssertFalse(app.buttons["live.send"].exists)
        tap("Not now")
        see("Keep it going.")
    }

    func testTurningHelpBackOnCanBeCancelled() {
        start("switched", from: .save)
        tap("first.signIn.apple")
        finishCopy()
        tap("Account and plan")
        verifyHelp(false)
        let control = app.switches["AI help"].firstMatch
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        tap("Not now")
        verifyHelp(false)
    }

    func testSignInAfterPracticeRequiresSeparateTransferChoice() {
        start()
        practice()
        tap("maya.learn")
        tap("Open Settings")
        focusLive()
        tap("Not now")
        tap("first.signIn.apple")
        XCTAssertTrue(app.alerts["Keep this practice?"].waitForExistence(timeout: 6))
        tap("Leave separate")
        finishCopy()
        openFeature("Teach it how you text")
        see("Maya")
        XCTAssertFalse(app.staticTexts["lowercase"].exists)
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
        tap("Account and plan")
        openFeature("Replay setup")
        button("maya.start")
        tap("tour.skip")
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
