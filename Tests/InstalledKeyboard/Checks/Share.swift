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
        XCTAssertTrue(control.isHittable)
        control.tap()
        let allow = settings.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 15))
        allow.tap()
        XCTAssertEqual(toggle.value as? String, "1")

        if ProcessInfo.processInfo.environment["NB_CHECK_SETUP"] == "1" {
            return try verifyGuidedSetup()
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
            item.tap()
        }
        // Full Access is already enabled. A private practice field must
        // still exclude third-party keyboards, even via the system picker.
        tap("voice.start")
        let scene = companion.textFields["voice.scene"]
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
        tap("Close practice")
        tap("tour.skip")
        tap("Open Settings")
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 5))
        companion.activate()
        tap("Try the keyboard")
        let field = companion.textFields["Practice typing"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        let switched = companion.staticTexts["NextBubble is open with Full Access."]
        if !switched.waitForExistence(timeout: 3) {
            dismissTutorial(in: companion)
            try chooseKeyboard(in: companion)
        }
        // The system can leave its own keys up after the globe menu closes.
        // Retry only from that state. Still require the real Full Access receipt.
        if !switched.waitForExistence(timeout: 10) {
            let retry = companion.staticTexts["Still seeing Apple’s keys? Tap the globe once to switch, or hold it and choose NextBubble again."]
            XCTAssertTrue(retry.exists)
            XCTAssertTrue(companion.keys.matching(NSPredicate(format: "label ==[c] 'h'")).firstMatch.exists)
            print("Installed keyboard needed the single-tap globe retry")
            globe.tap()
            XCTAssertTrue(switched.waitForExistence(timeout: 10))
        }
        tap("Continue")
        let paste = companion.buttons["Paste message and suggest replies"]
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        tap("Copy message")
        XCTAssertTrue(paste.waitForExistence(timeout: 5))
        XCTAssertFalse(companion.buttons["Show keyboard"].exists)
        let pasted = companion.staticTexts["Practice message read by NextBubble."]
        // A fresh install is tap-only. Leave the first copy unread,
        // visit Settings via help and return without changing permissions.
        // None of those actions may earn a paste or an Allow check.
        tap("Paste didn’t work?")
        tap("Open Settings")
        XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 5))
        companion.activate()
        XCTAssertTrue(companion.buttons["Copy and try again"].waitForExistence(timeout: 6))
        XCTAssertFalse(pasted.exists)
        XCTAssertFalse(companion.buttons["I chose Allow"].exists)
        tap("Copy and try again")
        XCTAssertTrue(companion.buttons["Paste message and suggest replies"].waitForExistence(timeout: 8))
        XCTAssertFalse(pasted.exists)
        tap("Paste message and suggest replies")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 2) { allow.tap() }
        XCTAssertTrue(pasted.waitForExistence(timeout: 8))
        tap("Try a copy from another app")
        // A tagged same-app copy cannot stand in for the separate cross-app check.
        tap("Check paste")
        let mismatch = companion.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Couldn’t read")).firstMatch
        XCTAssertTrue(mismatch.waitForExistence(timeout: 5))
        let source = XCUIApplication()
        source.launchArguments = ["-copyPractice"]
        source.launch()
        source.buttons["Copy test word"].tap()
        XCTAssertTrue(source.buttons["Test word copied"].waitForExistence(timeout: 4))
        companion.activate()
        XCTAssertTrue(companion.buttons["Check paste"].waitForExistence(timeout: 5))
        XCTAssertFalse(companion.buttons["I chose Allow"].exists)
        tap("Check paste")
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        else if companion.alerts.buttons["Allow Paste"].exists { companion.alerts.buttons["Allow Paste"].tap() }
        // The simulator can deny a programmatic read without presenting an alert.
        // Require an explicit system Paste and a real receipt in that case.
        if mismatch.exists {
            XCTAssertFalse(companion.buttons["I chose Allow"].exists)
            let once = companion.buttons["setup.pasteOnce"]
            XCTAssertTrue(once.waitForExistence(timeout: 4))
            once.tap()
        }
        XCTAssertTrue(companion.staticTexts["Read “popcorn”. This confirms one paste only."].waitForExistence(timeout: 8))
        XCTAssertFalse(companion.buttons["I chose Allow"].exists)
        XCTAssertFalse(companion.buttons["Continue"].exists)
        tap("Skip for now")
        tap("Take a practice screenshot")
        XCTAssertTrue(companion.staticTexts["Waiting for the practice chat…"].waitForExistence(timeout: 5))
        XCTAssertFalse(companion.buttons["Continue"].exists)

        // Send only this simulator's fictional lesson to the probe. No Photos
        // access, clipboard transfer, app test flags or fabricated receipt.
        let shot = companion.screenshot()
        let image = try XCTUnwrap(shot.image.jpegData(compressionQuality: 0.8))
        let probe = XCUIApplication()
        probe.launchArguments = ["-share"]
        probe.launchEnvironment["PRACTICE_IMAGE"] = image.base64EncodedString()
        probe.launch()
        try openShare(in: probe)
        let finish = probe.buttons["Finish practice"]
        XCTAssertTrue(finish.waitForExistence(timeout: 20))
        XCTAssertFalse(probe.buttons["Keep for review"].exists)
        finish.tap()
        XCTAssertTrue(finish.waitForNonExistence(timeout: 6))
        companion.activate()
        XCTAssertTrue(companion.staticTexts["4 messages read on your iPhone. You’ve practised sharing."].waitForExistence(timeout: 8))
        tap("Continue")
        XCTAssertTrue(companion.staticTexts["When should I help?"].waitForExistence(timeout: 5))
        companion.terminate()
        companion.launch()
        XCTAssertTrue(companion.staticTexts["Allow paste from other apps"].waitForExistence(timeout: 5))
        print("Verified installed keyboard practice, paste, screenshot and resume")
    }
}
#endif
