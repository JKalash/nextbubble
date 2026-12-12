#if targetEnvironment(simulator)
import XCTest

@MainActor final class Smoke: XCTestCase {
    private func installKeyboard() throws -> XCUIApplication {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for item in [settings.buttons["com.apple.settings.general"],
                     settings.buttons["com.apple.settings.general.keyboard"],
                     settings.cells["KEYBOARDS"], settings.cells["AddNewKeyboard"],
                     settings.cells["org.example.nextbubble.staging"]] {
            XCTAssertTrue(item.waitForExistence(timeout: 8), item.description)
            if !item.isHittable { settings.swipeUp() }
            item.tap()
        }
        XCTAssertTrue(settings.cells["org.example.nextbubble.staging.keyboard"].waitForExistence(timeout: 12))
        return settings
    }

    func capture(_ name: String) throws {
        let shot = XCUIScreen.main.screenshot()
        let photo = XCTAttachment(screenshot: shot)
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
        if name == "Installed" || name == "System" {
            XCTAssertEqual(shot.image.cgImage?.width, 1320)
            XCTAssertEqual(shot.image.cgImage?.height, 2868)
            try checkPortraitFaces(shot)
        }
    }

    func chooseKeyboard(in app: XCUIApplication) throws {
        app.buttons["Next keyboard"].press(forDuration: 1.2)
        let keyboard = app.cells.matching(NSPredicate(format: "label CONTAINS 'NextBubble'")).firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        keyboard.tap()
    }

    func dismissTutorial(in app: XCUIApplication) {
        if app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Speed up your typing'")).firstMatch.exists {
            app.buttons["Continue"].tap()
        }
    }

    func testInstalledKeyboard() throws {
        continueAfterFailure = false
        let settings = try installKeyboard()
        if let disposable = ProcessInfo.processInfo.environment["NB_SHARE_SIMULATOR"] {
            guard !disposable.isEmpty, disposable == ProcessInfo.processInfo.environment["SIMULATOR_UDID"] else {
                return XCTFail("Share handoff requires the runner’s temporary simulator.")
            }
            return try verifyHandoff(settings)
        }
        let app = XCUIApplication()
        app.launch()
        let field = app.textFields.firstMatch
        field.tap()
        let globe = app.buttons["Next keyboard"]
        XCTAssertTrue(globe.waitForExistence(timeout: 8))
        let setup = app.buttons["Set up replies"]
        sleep(3)
        dismissTutorial(in: app)
        if setup.exists {
            globe.tap()
            sleep(2)
            dismissTutorial(in: app)
        }
        XCTAssertTrue(app.keys["h"].waitForExistence(timeout: 5))
        try capture("System")
        globe.tap()
        if !setup.waitForExistence(timeout: 10), app.keys["h"].exists {
            try chooseKeyboard(in: app)
        }
        XCTAssertTrue(setup.waitForExistence(timeout: 10))
        sleep(1)
        try capture("Installed")

        // Tap actual screen coordinates measured from the reference, not the
        // accessibility elements inside the keyboard process.
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: 790.0/3, dy: 2218.0/3)).tap()
        XCTAssertEqual(field.value as? String, "h")
        origin.withOffset(CGVector(dx: 254.0/3, dy: 2554.0/3)).tap()
        let face = app.buttons["emoji-Faces-0"]
        XCTAssertTrue(face.waitForExistence(timeout: 4))
        face.tap()
        XCTAssertEqual(field.value as? String, "h😂")
        try capture("Emoji")
        app.buttons["Letters"].tap()
        app.buttons["j"].tap()
        XCTAssertEqual(field.value as? String, "h😂j")
        globe.press(forDuration: 1.2)
        XCTAssertTrue(app.cells["Emoji"].waitForExistence(timeout: 5))
        try capture("Switcher")
    }
}
#endif
