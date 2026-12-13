import XCTest

final class OpeningTests: FirstRunCase {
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
        see("Capitals")
        see("full stops")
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
    func testSponsoredMayaReceivesOnlyThisThreadInSpeakerOrder() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        start()
        tap("maya.start")
        type("i cancelled it actually", into: "maya.message")
        tap("maya.send")
        button("Stay offline")
        XCTAssertFalse(app.staticTexts["Maya, oh no, should i tell sam?"].exists)
        tap("Use OpenAI")
        see("Maya, oh no, should i tell sam?")
        type("yes please", into: "maya.message")
        tap("maya.send")
        see("Maya, will do. anything else?")
        type("all good thanks", into: "maya.message")
        tap("maya.send")
        see("Maya, sorted, i told him")
        button("maya.learn")
        shot("SponsoredConversation")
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
