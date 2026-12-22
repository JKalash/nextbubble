import XCTest

/// Fictional messages only. The interactive receipt fixture replaces trips to Settings.
@MainActor class FirstRunCase: XCTestCase {
    let app = XCUIApplication()

    enum Chapter: Int { case hello, learn, keyboard, live, save, paste, ready }

    func start(_ fixture: String = "interactive", from chapter: Chapter = .hello) {
        continueAfterFailure = false
        let trial = UUID().uuidString.lowercased()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + trial + ".invalid"
        app.launchEnvironment["SETUP_FIXTURE"] = fixture
        app.launchEnvironment["SETUP_TRIAL"] = trial
        if chapter != .hello { app.launchEnvironment["SEED_FIRST_RUN"] = String(chapter.rawValue) }
        app.launch()
        app.launchEnvironment.removeValue(forKey: "SEED_FIRST_RUN")
        button("maya.start")
        XCTAssertFalse(app.buttons["preview.lucia"].exists)
        XCTAssertFalse(app.buttons["Just look around first"].exists)
        if chapter != .hello {
            see("Welcome back.")
            tap("maya.start")
        }
    }

    @discardableResult func button(_ name: String, line: UInt = #line) -> XCUIElement {
        let match = app.buttons[name].firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 15), name, line: line)
        return match
    }

    func tap(_ name: String, line: UInt = #line) {
        let control = button(name, line: line)
        XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 5), name, line: line)
        settle(control)
        control.tap()
    }

    /// Panels slide in over half a second. A tap aimed at a moving button can miss it.
    private func settle(_ control: XCUIElement) {
        var last = control.frame
        for _ in 0..<10 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.55))
            let current = control.frame
            if current == last { return }
            last = current
        }
    }

    func see(_ label: String, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[label].firstMatch.waitForExistence(timeout: 7), label, line: line)
    }

    func openFeature(_ label: String, line: UInt = #line) {
        let link = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), label, line: line)
        link.tap()
    }

    func shot(_ name: String, settle: TimeInterval = 0.55) {
        RunLoop.current.run(until: Date().addingTimeInterval(settle))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "V2-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func type(_ message: String, into id: String, line: UInt = #line) {
        let field = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6), id, line: line)
        // A tap during the screen's entrance can be dropped. Require real focus.
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<3 {
            field.tap()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: focused, object: field)], timeout: 3) == .completed { break }
        }
        field.typeText(message)
    }

    func practice(open: Bool = true) {
        if open { tap("maya.start") }
        see("Maya")
        for (i, reply) in ["uh oh what did you do", "maya why haha", "not weird he can come"].enumerated() {
            type(reply, into: "maya.message")
            tap("maya.send")
            XCTAssertFalse(app.alerts.firstMatch.exists)
            if i == 1 { shot("Chat", settle: 1.7) }
        }
        see("Your Bubbleprint grows as you text.")
        see("Sample complete.")
        shot("Learning")
    }

    func focusLive() {
        let field = app.descendants(matching: .any)["live.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 7))
        field.tap()
    }

    func finishSample(spanish: Bool = false) {
        tap("paste.send")
        tap(spanish ? "Siguiente" : "Next")
        tap(spanish ? "Haz una captura" : "Take a screenshot")
        tap(spanish ? "Vista previa de la captura" : "Screenshot preview")
        tap("NextBubble")
        tap(spanish ? "Siguiente" : "Next")
    }

    func tryCopy() {
        button("paste.message").press(forDuration: 0.6)
        tap("paste.copy")
        tap("paste.insert")
        finishSample()
        see("Copy a word from Notes.")
    }
}

final class FirstRunTests: FirstRunCase {
    func testOnePathFromFirstReplyToHome() {
        start()
        shot("Welcome")
        practice()
        tap("maya.learn")
        see("Add the keyboard.")
        see("Full Access lets it help with what you type.")
        shot("AddKeyboard")
        tap("Open Settings")
        let live = app.descendants(matching: .any)["live.field"].firstMatch
        XCTAssertTrue(live.waitForExistence(timeout: 6))
        shot("Live")
        live.tap()
        XCTAssertFalse(app.buttons["Turn on"].exists)
        type("yeah", into: "live.field")
        tap("live.suggestion")
        button("live.send")
        shot("Draft")
        tap("live.send")
        tap("Next")
        button("first.signIn.later")
        shot("SignIn")
        tap("first.signIn.later")
        button("paste.message").press(forDuration: 0.6)
        tap("paste.copy")
        button("paste.insert")
        shot("Meaning")
        tap("paste.insert")
        finishSample()
        button("Later")
        button("Check paste")
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        app.terminate()
        app.launch()
        tap("Check paste")
        tap("Open Settings")
        app.terminate()
        app.launch()
        button("I chose Allow")
        XCTAssertFalse(app.staticTexts["Welcome back."].exists)
        shot("Paste")
        tap("Later")
        see("You’re ready.")
        button("Done")
        shot("Ready")
        tap("Done")
        button("Account and plan")
        shot("Home")
        app.terminate()
        app.launch()
        button("Account and plan")
        XCTAssertFalse(app.buttons["maya.start"].exists)
    }

    func testSkipAndDiscoverOnDaySeven() {
        start("ready")
        tap("tour.skip")
        button("Account and plan")
        app.terminate()
        app.launchArguments = ["-quiet.firstHomeVisit", "1"]
        app.launch()
        see("Hi again.")
        shot("DaySeven")
        openFeature("What it can do")
        see("Help as you type.")
        shot("LiveDemo", settle: 2)
        tap("Next")
        see("sure, everything ok?")
        shot("CopyDemo")
        tap("Next")
        see("¡sí! ¿sobre las 7?")
        shot("TranslationDemo")
        tap("Next")
        see("can’t this saturday, sorry!")
        shot("ReplyDemo")
        tap("Next")
        see("want to meet up next week?")
        shot("SelectionDemo")
        tap("Next")
        see("It shows up when it can help.")
        shot("EndDemo")
        tap("Done")
        openFeature("Share a screenshot")
        button("Take a screenshot")
        shot("ShareStart")
        tap("Take a screenshot")
        button("Screenshot preview")
        shot("Thumbnail")
        tap("Screenshot preview")
        button("NextBubble")
        shot("Sheet")
        tap("NextBubble")
        see("Not sure who said what? It asks you.")
        shot("Context")
        tap("Done")
        button("Account and plan")
    }

    func testSettingsRelaunchOpensPracticeWithoutClaimingAccess() {
        app.launchEnvironment["INTERRUPT_SETTINGS"] = "1"
        start("missing", from: .keyboard)
        tap("Open Settings")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "INTERRUPT_SETTINGS")
        app.launch()
        let field = app.descendants(matching: .any)["live.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 7))
        XCTAssertFalse(app.staticTexts["Welcome back."].exists)
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        field.tap()
        button("Check Full Access")
        XCTAssertFalse(app.buttons["Turn on"].exists)
        tap("Check Full Access")
        button("Open Settings again")
    }

    func testDeclineLearningAndResumeAtKeyboard() {
        start()
        practice()
        tap("maya.decline")
        button("Open Settings")
        app.terminate()
        app.launch()
        see("Welcome back.")
        shot("Resume")
        tap("maya.start")
        see("Add the keyboard.")
        button("Open Settings")
        XCTAssertFalse(app.buttons["maya.send"].exists)
    }
}
