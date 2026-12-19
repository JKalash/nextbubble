import XCTest

final class OpeningTests: FirstRunCase {
    func testUnavailableExtraPracticePreservesExistingLearning() {
        start("ready")
        tap("tour.skip")
        tap("Account and plan")
        openFeature("My Bubbleprint")
        let toggle = app.switches["style.learning"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        if toggle.value as? String == "0" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        openFeature("Teach it how you text")
        see("Live replies are off")
        XCTAssertFalse(app.textFields["maya.message"].exists)
        XCTAssertFalse(app.staticTexts["Maya, ok wait it gets better"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, "1")
    }

    func testExtraPracticeOpensWithANewSituation() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        tap("tour.skip")
        openFeature("Teach it how you text")
        see("Maya, can you cover for me tomorrow?")
        XCTAssertFalse(app.staticTexts["Maya, ok sit down for a sec"].exists)
        app.terminate()
        app.launch()
        openFeature("Teach it how you text")
        see("Maya, so i need your take on something")
        XCTAssertFalse(app.staticTexts["Maya, can you cover for me tomorrow?"].exists)
    }

    func testOneInvitationWithoutAChoiceOfSituations() {
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        start("missing")
        XCTAssertTrue(button("maya.start").isHittable)
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        XCTAssertFalse(app.buttons["preview.sam"].exists)
        XCTAssertFalse(app.buttons["preview.dani"].exists)
        shot("WelcomeLarge")
        tap("maya.start")
        see("Maya")
        XCTAssertFalse(app.buttons["tour.skip"].exists)
        XCTAssertFalse(button("maya.send").isEnabled)
        XCTAssertFalse(app.buttons["maya.learn"].exists)
    }

    func testOfflinePracticeShowsOwnPatternsBeforeSavingAnything() {
        start()
        tap("maya.start")
        for line in ["What happened.", "Oh no.", "Of course he can come."] {
            type(line, into: "maya.message")
            XCTAssertFalse(app.buttons["maya.learn"].exists)
            tap("maya.send")
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
        see("Your Bubbleprint grows as you text.")
        see("Sample complete.")
        XCTAssertFalse(app.staticTexts["Here’s you so far"].exists)
        XCTAssertFalse(app.textFields["maya.message"].exists)
        tap("maya.decline")
        see("Add the keyboard.")
        app.terminate()
        app.launch()
        tap("tour.skip")
        openFeature("Teach it how you text")
        see("Maya")
        XCTAssertFalse(app.staticTexts["Capitals"].exists)
    }

    func testIncompletePracticeDoesNotPersistRawAnswers() {
        start()
        tap("maya.start")
        let sentence = "please keep it a surprise"
        type(sentence, into: "maya.message")
        tap("maya.send")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        see("You, " + sentence)
        app.terminate()
        app.launch()
        see("Welcome back.")
        tap("maya.start")
        see("Maya")
        XCTAssertFalse(app.staticTexts["You, " + sentence].exists)
        XCTAssertFalse(app.buttons["maya.learn"].exists)
    }

    func testPrivatePracticeDoesNotCreateStyleFromSensitiveMessages() {
        start()
        tap("maya.start")
        for line in ["otp", "code: 1234", "123456"] {
            type(line, into: "maya.message")
            tap("maya.send")
            XCTAssertFalse(app.alerts.firstMatch.exists)
        }
        see("Your Bubbleprint grows as you text.")
        XCTAssertFalse(app.staticTexts["Here’s you so far"].exists)
        tap("maya.decline")
        see("Add the keyboard.")
    }
}

extension OpeningTests {
    func testLongReplyStaysEditableBeforeConsent() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        tap("maya.start")
        see("Maya, ok sit down for a sec")
        let prefix = String(repeating: "maybe later ", count: 33) + "okay"
        let suffix = " actually no"
        type(prefix + suffix, into: "maya.message")
        let field = app.textFields["maya.message"]
        XCTAssertEqual(field.value as? String, prefix + suffix)
        let warning = app.staticTexts["maya.lengthWarning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 3))
        XCTAssertFalse(button("maya.send").isEnabled)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: suffix.count))
        XCTAssertEqual(field.value as? String, prefix)
        XCTAssertTrue(button("maya.send").isEnabled)
        XCTAssertFalse(warning.exists)
        field.typeText(suffix)
        XCTAssertTrue(warning.waitForExistence(timeout: 3))
        field.typeText(XCUIKeyboardKey.return.rawValue)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(field.value as? String, prefix + suffix)
    }

    func testPrivatePracticeOffersEditingBeforeAIConsent() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        tap("maya.start")
        let privateDraft = "code: 1234"
        type(privateDraft, into: "maya.message")
        tap("maya.send")
        see("maya.private")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(button("maya.send").label, "Send offline")
        XCTAssertEqual(app.textFields["maya.message"].value as? String, privateDraft)
        tap("maya.send")
        see("You, " + privateDraft)
        see("Maya, ok wait it gets better")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testSponsoredMayaReceivesOnlyThisThreadInSpeakerOrder() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        see("maya.agreement")
        XCTAssertEqual(button("maya.start").label, "Agree & start")
        tap("maya.start")
        type("i cancelled it actually", into: "maya.message")
        XCTAssertFalse(app.staticTexts["maya.disclosure"].exists)
        XCTAssertEqual(button("maya.send").label, "Send")
        XCTAssertFalse(app.staticTexts["Maya, oh no, should i tell sam?"].exists)
        shot("MayaFirstSend")
        tap("maya.send")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        see("Maya, oh no, should i tell sam?")
        XCTAssertFalse(app.staticTexts["maya.disclosure"].exists)
        XCTAssertEqual(button("maya.send").label, "Send")
        type("yes please", into: "maya.message")
        tap("maya.send")
        see("Maya, will do. anything else?")
        type("all good thanks", into: "maya.message")
        tap("maya.send")
        see("Maya, sorted, i told him")
        see("Meet your Bubbleprint.")
        see("Your short replies end on a warm note.")
        see("No problem. Thanks for asking.")
        see("no worries thanks for asking")
        see("Does that sound like you?")
        XCTAssertFalse(app.buttons["maya.learn"].exists)
        shot("SponsoredConversation")
        tap("bubbleprint.edit")
        let field = app.descendants(matching: .any)["bubbleprint.version"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "no worries thanks for asking")
        field.tap()
        field.typeText(" haha")
        tap("bubbleprint.save")
        see("Your version")
        tap("maya.learn")
        see("Add the keyboard.")
        // Adding a keyboard can kill the app. Simulate this before sign-in.
        app.terminate()
        app.launch()
        see("Welcome back.")
        XCTAssertFalse(app.staticTexts["maya.agreement"].exists)
        tap("maya.start")
        tap("Open Settings")
        focusLive()
        type("yeah", into: "live.field")
        tap("live.suggestion")
        XCTAssertFalse(app.buttons["Turn on"].exists)
        tap("live.send")
        tap("Next")
        see("Your Bubbleprint is on this iPhone.")
        tap("first.signIn.apple")
        button("paste.message")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tryCopy()
        tap("Later")
        tap("Done")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your short replies end on a warm note.'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 7), app.debugDescription)
        shot("SignedInBubbleprint")
        card.tap()
        XCTAssertTrue(app.buttons["bubbleprint.try"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["Learn with OpenAI"].exists)
        XCTAssertFalse(app.staticTexts["Still getting to know you"].exists)
        app.terminate()
        app.launchEnvironment["VERIFY_MAYA_RELAUNCH"] = "1"
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 6))
    }

    func testBubbleprintBuildsLocallyWhenServerRejectsStudy() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        app.launchEnvironment["FIXTURE_BUBBLEPRINT_ERROR"] = "1"
        start()
        tap("maya.start")
        for (reply, expected) in [("i cancelled it actually", "Maya, oh no, should i tell sam?"),
                                  ("yes please", "Maya, will do. anything else?"),
                                  ("all good thanks", "Maya, sorted, i told him")] {
            type(reply, into: "maya.message")
            tap("maya.send")
            see(expected)
        }
        see("Meet your Bubbleprint.")
        XCTAssertFalse(app.staticTexts["Your Bubbleprint couldn’t load."].exists)
        XCTAssertFalse(app.buttons["maya.retryStudy"].exists)
        see("Quick, lowercase replies that keep things effortless.")
        see("sounds good, let me check")
        tap("bubbleprint.yes")
        tap("maya.learn")
        see("Add the keyboard.")
    }

    func testOfflinePracticeShowsNoOnlinePrompt() {
        start()
        tap("maya.start")
        type("what happened", into: "maya.message")
        tap("maya.send")
        XCTAssertFalse(app.staticTexts["maya.disclosure"].exists)
        see("Sample chat. Maya’s replies are prewritten.")
        see("Maya, ok wait it gets better")
        type("its a surprise", into: "maya.message")
        tap("maya.send")
        see("Maya, also no phones inside. they literally take them at the door")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
