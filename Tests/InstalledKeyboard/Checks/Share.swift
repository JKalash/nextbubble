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

        let app = XCUIApplication()
        app.launchArguments = ["-share"]
        app.launch()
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
        try capture("SystemShare")
        destination.tap()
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
        // Match the keyboard by name to avoid relying on cycling order.
        if !review.waitForExistence(timeout: 3) {
            dismissTutorial(in: app)
            if app.keys["h"].waitForExistence(timeout: 10) {
                try chooseKeyboard(in: app)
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
}
#endif
