import XCTest

@MainActor final class VoiceEditTests: XCTestCase {
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func seededApp() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "qr-roundtrip-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["SEED_PRINT"] = "1"
        return app
    }

    private func openPrint(_ app: XCUIApplication) {
        app.launch()
        app.launchEnvironment["SEED_PRINT"] = nil
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS 'My Bubbleprint'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        XCTAssertTrue(app.staticTexts["Quietly curious"].waitForExistence(timeout: 5))
    }

    func testBubbleprintQRRoundTrip() {
        let app = seededApp()
        app.launchEnvironment["CHECK_QR"] = "1"
        app.launch()
        let status = app.staticTexts["fixture.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "QR round trip verified")
    }

    func testBubbleprintSharingSurvivesRestart() {
        let app = seededApp()
        openPrint(app)
        XCTAssertTrue(app.buttons["bubbleprint.share"].waitForExistence(timeout: 5))
        app.terminate()
        openPrint(app)
        app.buttons["bubbleprint.share"].tap()
        XCTAssertTrue(app.buttons["Share for Stories"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Share link"].exists)
    }

    func testBubbleprintPersonalVocabulary() {
        let app = seededApp()
        openPrint(app)
        let remove = app.buttons.matching(NSPredicate(format: "label == 'Remove' AND value == 'waittt'")).firstMatch
        if !remove.exists || !remove.isHittable { app.swipeUp() }
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 4))
        app.buttons["Undo"].tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 4))
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 4))
        app.terminate()
        openPrint(app)
        app.swipeUp()
        XCTAssertTrue(app.staticTexts["What it’s learned"].exists)
        XCTAssertFalse(remove.exists)
    }

    private func openVoice(_ app: XCUIApplication) {
        // The detailed edit history is an isolated editor, no longer a Home link.
        app.launchEnvironment["UX_ENTRY"] = "voice"
        app.launch()
        app.launchEnvironment["SEED_EDITS"] = nil
        XCTAssertTrue(app.staticTexts["What it knows"].waitForExistence(timeout: 5))
    }

    func testForgetShortcutWithRepeatedEvidence() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "shortcut-edits-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["SEED_EDITS"] = "1"
        openVoice(app)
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
        openVoice(app)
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
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["SEED_EDITS"] = "1"
        openVoice(app)
        let group = app.buttons["English · 2 edits"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        let hint = app.staticTexts["Suggest fewer emoji"]
        XCTAssertTrue(hint.waitForExistence(timeout: 4))
        XCTAssertFalse(app.switches["voice.edits"].firstMatch.exists)
        func setLearning(_ enabled: Bool) {
            let controls = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Learning controls'")).firstMatch
            if !controls.isHittable { app.swipeUp() }
            controls.tap()
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'My Bubbleprint'")).firstMatch.tap()
            let toggle = app.switches["style.learning"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 4))
            XCTAssertEqual(toggle.value as? String, enabled ? "0" : "1")
            // The seed grants edit learning alone. Turning the master switch
            // off and back on is an explicit choice to enable both sources.
            let before = enabled ? "Paused." : "Learning from edits only"
            XCTAssertTrue(toggle.label.contains(before), toggle.label)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
            let after = enabled ? "Learning from edits and typing" : "Paused."
            XCTAssertTrue(toggle.label.contains(after), toggle.label)
            app.terminate()
            openVoice(app)
            XCTAssertTrue(group.waitForExistence(timeout: 4))
        }
        setLearning(false)
        XCTAssertTrue(hint.waitForNonExistence(timeout: 3))
        setLearning(true)
        XCTAssertTrue(hint.waitForExistence(timeout: 3))
        shot("VoiceEditPreference")
        group.tap()
        app.buttons["Delete edit"].firstMatch.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout: 3))
        app.terminate()
        app.launchEnvironment["SEED_EDITS"] = nil
        openVoice(app)
        let remaining = app.buttons["English · 1 edit"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        remaining.tap()
        XCTAssertTrue(app.buttons["Delete edit"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(hint.exists)
    }
}
