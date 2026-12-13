import XCTest

@MainActor final class VoiceEditTests: XCTestCase {
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testForgetShortcutWithRepeatedEvidence() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "shortcut-edits-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-companionSeenDemo", "YES", "-onboardingSetupActive", "NO"]
        func openVoice() {
            app.launch()
            let voice = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your voice'")).firstMatch
            XCTAssertTrue(voice.waitForExistence(timeout: 5))
            voice.tap()
        }
        app.launchEnvironment["SEED_EDITS"] = "1"
        openVoice()
        let group = app.buttons["English · 4 edits"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        group.tap()
        XCTAssertTrue(app.staticTexts["Learned from 2 different drafts."].waitForExistence(timeout: 4))
        let forget = app.buttons["Forget “lemme”"]
        XCTAssertTrue(forget.waitForExistence(timeout: 3))
        shot("ShortcutEvidence")
        forget.tap()
        let confirm = app.buttons["Delete 3 supporting edits"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        shot("ShortcutConfirmation")
        app.buttons["Keep edits"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 3))
        XCTAssertTrue(group.exists)
        forget.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(forget.waitForNonExistence(timeout: 4))
        app.terminate()
        app.launchEnvironment["SEED_EDITS"] = nil
        openVoice()
        let remaining = app.buttons["English · 1 edit"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        remaining.tap()
        XCTAssertTrue(app.staticTexts["good morning"].waitForExistence(timeout: 3))
        XCTAssertFalse(forget.exists)
    }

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
        shot("VoiceEditPreference")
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
