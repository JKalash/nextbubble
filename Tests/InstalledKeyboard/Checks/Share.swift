#if targetEnvironment(simulator)
import XCTest

@MainActor extension Smoke {
    // The launcher opts in only for a newly created simulator, in a
    // separate run from the grid test. Neither app has an account.
    func verifyHandoff(_ settings: XCUIApplication) throws {
        settings.cells["org.example.nextbubble.staging.keyboard"].tap()
        let toggle = settings.switches["Allow Full Access"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, "0")
        // The outer accessibility switch spans the label and the control.
        // Wait for the small switch itself after the Settings push transition.
        let control = toggle.switches.firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 10))
        XCTAssertTrue(control.wait(for: \.isHittable, toEqual: true, timeout: 5))
        // Settings exposes the switch before the navigation slide has finished.
        Thread.sleep(forTimeInterval: 0.8)
        control.tap()
        let allow = settings.buttons["Allow"]
        if !allow.waitForExistence(timeout: 4), toggle.value as? String == "0", control.isHittable {
            control.tap()
        }
        XCTAssertTrue(allow.waitForExistence(timeout: 12))
        allow.tap()
        XCTAssertEqual(toggle.value as? String, "1")

        if ProcessInfo.processInfo.environment["NB_CHECK_SETUP"] == "1" {
            try verifyGuidedSetup()
        }
        let app = XCUIApplication()
        app.launchArguments = ["-share"]
        app.launch()
        try openShare(in: app)
        let hide = app.buttons["Hide name"]
        XCTAssertTrue(hide.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Mira"].exists)
        XCTAssertTrue(app.buttons["Me, I finish at five"].exists)
        XCTAssertTrue(app.buttons["Them, Coffee at six?"].exists)
        hide.tap()
        let omit = app.buttons["Them, Private appointment"]
        omit.tap()
        XCTAssertEqual(omit.value as? String, "Left out")
        XCTAssertFalse(app.staticTexts["Mira"].exists)
        try capture("SystemOmission")
        // This fixture has no account. The same offline handoff is available
        // in the companion and on a keyboard with Full Access.
        XCTAssertFalse(app.buttons["Use in keyboard"].exists)
        app.buttons["Keep for review"].tap()

        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let globe = app.buttons["Next keyboard"]
        XCTAssertTrue(globe.waitForExistence(timeout: 8))
        let review = app.buttons["Review screenshot"]
        // A cold launch can show the globe before the system keys.
        // Try the same quick switch as the installed typing check. Some iOS
        // simulators lose the remote keyboard accessibility tree after
        // dismissing the long-press menu. Use that menu if cycling misses.
        if !review.waitForExistence(timeout: 3) {
            dismissTutorial(in: app)
            if app.keys["h"].waitForExistence(timeout: 10) {
                globe.tap()
                if !review.waitForExistence(timeout: 4), !app.buttons["h"].exists {
                    try chooseKeyboard(in: app)
                }
            }
        }
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        try capture("SystemHandoff")
        review.tap()
        XCTAssertTrue(app.buttons["Edit message, Coffee at six?"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Edit message, I finish at five"].exists)
        XCTAssertFalse(app.buttons["Edit message, Private appointment"].exists)
        XCTAssertTrue(app.staticTexts["Chat screenshot"].exists)
        XCTAssertTrue(app.staticTexts["Reply to “Coffee at six?”"].exists)
        try capture("SystemReview")
        app.buttons["Discard screenshot"].tap()
        XCTAssertTrue(app.buttons["h"].waitForExistence(timeout: 5))
        XCTAssertFalse(review.exists)
        XCTAssertEqual(field.value as? String, "Type here")
        print("Verified shared screenshot in installed keyboard")
    }

    private func openShare(in app: XCUIApplication) throws {
        app.buttons["Share sample"].tap()
        let destination = app.cells.matching(NSPredicate(format: "label == 'NextBubble'")).firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 20))
        // The remote sheet advertises its cells before the presentation
        // animation finishes. A tap during that slide can miss the icon.
        let deadline = Date().addingTimeInterval(8)
        var previous: CGRect
        repeat {
            previous = destination.frame
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertLessThan(Date(), deadline)
        } while previous != destination.frame || !destination.isHittable
        if app.launchEnvironment["PRACTICE_IMAGE"] == nil { try capture("SystemShare") }
        destination.tap()
    }

    private func verifyGuidedSetup() throws {
        let companion = XCUIApplication(bundleIdentifier: "org.example.nextbubble.staging")
        companion.launch()
        func tap(_ title: String) {
            let item = companion.buttons[title].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 8), title)
            XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 5), title)
            // Wait for the staggered entrance to settle before tapping the sheet.
            Thread.sleep(forTimeInterval: 0.55)
            item.tap()
        }
        // Even after enabling Full Access the private Maya chat cannot use the extension.
        tap("maya.start")
        let scene = companion.textFields["maya.message"]
        XCTAssertTrue(scene.waitForExistence(timeout: 8))
        scene.tap()
        dismissTutorial(in: companion)
        XCTAssertTrue(companion.keys.matching(NSPredicate(format: "label ==[c] 'h'")).firstMatch.waitForExistence(timeout: 8))
        let globe = companion.buttons["Next keyboard"]
        if globe.exists {
            globe.press(forDuration: 1.2)
            let option = companion.cells.matching(NSPredicate(format: "label CONTAINS 'NextBubble'")).firstMatch
            XCTAssertFalse(option.waitForExistence(timeout: 2))
            scene.tap()
        }
        for line in ["what happened", "oh wow", "sure he can come"] {
            scene.tap()
            scene.typeText(line)
            let send = companion.buttons["maya.send"]
            XCTAssertTrue(send.wait(for: \.isEnabled, toEqual: true, timeout: 8))
            send.tap()
            XCTAssertFalse(companion.alerts.firstMatch.exists)
        }
        tap("maya.decline")
        func visitSettings() {
            tap("Open Settings")
            XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 6))
            companion.activate()
        }
        if companion.buttons["Next"].waitForExistence(timeout: 2) { tap("Next") } else { visitSettings() }
        let field = companion.descendants(matching: .any)["live.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        // The practice tip requires a current Full Access receipt.
        let switched = companion.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Try “'")).firstMatch
        if !switched.waitForExistence(timeout: 3) {
            dismissTutorial(in: companion)
            try chooseKeyboard(in: companion)
        }
        if !switched.waitForExistence(timeout: 10) {
            XCTAssertTrue(companion.keys.matching(NSPredicate(format: "label ==[c] 'h'")).firstMatch.exists)
            print("Installed keyboard needed the single-tap globe retry")
            globe.tap()
            XCTAssertTrue(switched.waitForExistence(timeout: 10))
        }
        try capture("SystemLiveHelp")
        XCTAssertFalse(companion.buttons["Turn on"].exists)
        // Type with the installed extension, not XCTest's system keyboard.
        for key in ["y", "e", "a", "h"] {
            let letter = companion.buttons.matching(NSPredicate(format: "label ==[c] %@", key)).firstMatch
            XCTAssertTrue(letter.waitForExistence(timeout: 8))
            letter.tap()
        }
        tap("live.suggestion")
        XCTAssertTrue(companion.staticTexts["In the box. Nothing sent."].waitForExistence(timeout: 5))
        tap("live.send")
        tap("Next")
        tap("first.signIn.later")
        tap("paste.copy")
        tap("paste.insert")
        tap("Next")
        XCTAssertFalse(companion.buttons["Open Settings"].exists)
        XCTAssertFalse(companion.buttons["I chose Allow"].exists)
        tap("Check paste")
        let mismatch = companion.staticTexts["Copy only the word popcorn and allow paste."]
        XCTAssertTrue(mismatch.waitForExistence(timeout: 5))
        XCTAssertFalse(companion.buttons["I chose Allow"].exists)
        // The same-app tagged copy is insufficient. Supply a genuine cross-app copy.
        let source = XCUIApplication()
        source.launchArguments = ["-copyPractice"]
        source.launch()
        source.buttons["Copy test word"].tap()
        XCTAssertTrue(source.buttons["Test word copied"].waitForExistence(timeout: 4))
        companion.activate()
        tap("Check paste")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        else if companion.alerts.buttons["Allow Paste"].exists { companion.alerts.buttons["Allow Paste"].tap() }
        if mismatch.exists { tap("setup.pasteOnce") }
        XCTAssertTrue(companion.buttons["Later"].waitForExistence(timeout: 8))
        XCTAssertFalse(companion.buttons["I chose Allow"].exists)
        visitSettings()
        XCTAssertTrue(companion.buttons["I chose Allow"].waitForExistence(timeout: 8))
        // Do not falsely assert an iOS Allow setting. Resume this chapter after relaunch.
        companion.terminate()
        companion.launch()
        XCTAssertTrue(companion.buttons["I chose Allow"].waitForExistence(timeout: 8))
        XCTAssertFalse(companion.staticTexts["Welcome back."].exists)
        tap("Later")
        tap("Done")
        XCTAssertTrue(companion.buttons["Account and plan"].waitForExistence(timeout: 6))
        print("Verified installed keyboard practice, paste and resume")
        // verifyHandoff follows with the real share extension and a fictional image.
    }
}
#endif
