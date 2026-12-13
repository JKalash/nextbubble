import XCTest

@MainActor final class VoiceEditTests: XCTestCase {
    func testInspectPauseAndDeleteReactionPreference() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "reaction-edits-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-companionSeenDemo", "YES", "-onboardingSetupActive", "NO"]
        func openVoice() {
            app.launch()
            let voice = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your voice'")).firstMatch
            XCTAssertTrue(voice.waitForExistence(timeout: 5))
            voice.tap()
        }
        app.launchEnvironment["SEED_EDITS"] = "1"
        openVoice()
        let group = app.buttons["English · 2 edits"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.tap()
        let hint = app.staticTexts["Suggest fewer emoji"]
        XCTAssertTrue(hint.waitForExistence(timeout: 4))
        let toggle = app.switches["voice.edits"].firstMatch.switches.firstMatch
        toggle.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout: 3))
        toggle.tap()
        XCTAssertTrue(hint.waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "VoiceEditPreference"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Delete edit"].firstMatch.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout: 3))
        app.terminate()
        app.launchEnvironment["SEED_EDITS"] = nil
        openVoice()
        let remaining = app.buttons["English · 1 edit"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        remaining.tap()
        XCTAssertTrue(app.buttons["Delete edit"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(hint.exists)
    }
}
