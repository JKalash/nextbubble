import XCTest

final class OpeningTests: FirstRunCase {
    func testDecliningPracticePausesExistingLearning() {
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
        practice(open: false)
        tap("maya.decline")
        tap("Account and plan")
        openFeature("My Bubbleprint")
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, "0")
        XCTAssertFalse(app.buttons["Forget all of it"].exists)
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
        for (index, line) in ["What happened.", "Oh no.", "Of course he can come."].enumerated() {
            type(line, into: "maya.message")
            XCTAssertFalse(app.buttons["maya.learn"].exists)
            tap("maya.send")
            if index == 0, app.alerts.buttons["Stay offline"].waitForExistence(timeout: 1) {
                tap("Stay offline")
            }
        }
        see("Keep learning how you text?")
        see("Here’s you so far")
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
        if app.alerts.buttons["Stay offline"].waitForExistence(timeout: 1) { tap("Stay offline") }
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
            if app.alerts.buttons["Stay offline"].waitForExistence(timeout: 0.8) { tap("Stay offline") }
        }
        see("Keep learning how you text?")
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
        see("Maya, ok don’t be mad")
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
        button("Edit reply")
        XCTAssertFalse(app.alerts.buttons["Use AI"].exists)
        tap("Edit reply")
        XCTAssertEqual(app.textFields["maya.message"].value as? String, privateDraft)
        tap("maya.send")
        tap("Stay offline")
        see("You, " + privateDraft)
        see("Maya, i kind of told sam about your birthday thing 🙈")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    func testSponsoredMayaReceivesOnlyThisThreadInSpeakerOrder() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        tap("maya.start")
        type("i cancelled it actually", into: "maya.message")
        tap("maya.send")
        button("Stay offline")
        XCTAssertFalse(app.staticTexts["Maya, oh no, should i tell sam?"].exists)
        tap("Use AI")
        see("Maya, oh no, should i tell sam?")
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
    }

    func testChoosingOfflineAvoidsSponsoredConversation() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        tap("maya.start")
        type("what happened", into: "maya.message")
        tap("maya.send")
        tap("Stay offline")
        see("Offline. Maya’s lines are pre-written.")
        see("Maya, i kind of told sam about your birthday thing 🙈")
        type("its a surprise", into: "maya.message")
        tap("maya.send")
        see("Maya, he wants to come. is that weird??")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
