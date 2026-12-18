import XCTest

@MainActor final class VoiceEditTests: XCTestCase {
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIApplication().screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testBubbleprintQRAndLockSurviveRestart() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "qr-roundtrip-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-firstRun.v2.done","YES","-onboardingSetupActive","NO"]
        func open() {
            app.launch()
            let entry = app.buttons.matching(NSPredicate(format:"label CONTAINS 'My Bubbleprint'")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout:8))
            entry.tap()
            XCTAssertTrue(app.staticTexts["Quietly curious"].waitForExistence(timeout:5))
            let patterns = app.buttons.matching(NSPredicate(format:"label CONTAINS 'New in your Bubbleprint' OR label CONTAINS 'Explore my patterns'")).firstMatch
            XCTAssertTrue(patterns.waitForExistence(timeout:5))
            patterns.tap()
        }
        app.launchEnvironment["SEED_PRINT"] = "1"
        open()
        let lock = app.buttons["Lock"]
        XCTAssertTrue(lock.waitForExistence(timeout:4))
        lock.tap()
        XCTAssertTrue(app.buttons["Unlock"].waitForExistence(timeout:4))
        app.terminate()
        app.launchEnvironment["SEED_PRINT"] = nil
        open()
        XCTAssertTrue(app.buttons["Unlock"].waitForExistence(timeout:4))
        app.buttons["bubbleprint.share"].tap()
        let qr = app.buttons["Offline QR"]
        XCTAssertTrue(qr.waitForExistence(timeout:5))
        if !qr.isHittable { app.swipeUp() }
        qr.tap()
        XCTAssertTrue(app.buttons["Share QR"].waitForExistence(timeout:5))
        XCTAssertFalse(app.buttons["Create link"].exists)
    }

    func testBubbleprintPersonalVocabulary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "qr-roundtrip-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-firstRun.v2.done","YES","-onboardingSetupActive","NO"]
        func openWords() {
            app.launch()
            let entry = app.buttons.matching(NSPredicate(format:"label CONTAINS 'My Bubbleprint'")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout:8))
            entry.tap()
            let explore = app.buttons.matching(NSPredicate(format:"label CONTAINS 'New in your Bubbleprint' OR label CONTAINS 'Explore my patterns'")).firstMatch
            XCTAssertTrue(explore.waitForExistence(timeout:5))
            explore.tap()
            let words = app.buttons["Words and phrases"]
            XCTAssertTrue(words.waitForExistence(timeout:4))
            if !words.isHittable { app.swipeUp() }
            words.tap()
        }
        app.launchEnvironment["SEED_PRINT"] = "1"
        openWords()
        let add = app.buttons["Add a word to avoid"]
        XCTAssertTrue(add.waitForExistence(timeout:4))
        if !add.isHittable { app.swipeUp() }
        add.tap()
        let dialog = app.alerts.firstMatch
        XCTAssertTrue(dialog.waitForExistence(timeout:4))
        let input = dialog.textFields.firstMatch
        input.tap()
        input.typeText("lol")
        dialog.buttons["Save"].tap()
        let word = app.staticTexts["lol"]
        XCTAssertTrue(word.waitForExistence(timeout:4))
        app.terminate()
        app.launchEnvironment["SEED_PRINT"] = nil
        openWords()
        XCTAssertTrue(word.waitForExistence(timeout:4))
        let remove = app.buttons.matching(NSPredicate(format:"label == 'Forget' AND value == 'lol'")).firstMatch
        if !remove.isHittable { app.swipeUp() }
        remove.tap()
        XCTAssertTrue(word.waitForNonExistence(timeout:4))
    }

    func testForgetShortcutWithRepeatedEvidence() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "shortcut-edits-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        func openVoice() {
            app.launch()
            let style = app.buttons.matching(NSPredicate(format: "label CONTAINS 'My Bubbleprint'")).firstMatch
            XCTAssertTrue(style.waitForExistence(timeout: 5))
            style.tap()
            let edits = app.buttons["Saved edits and examples"].firstMatch
            XCTAssertTrue(edits.waitForExistence(timeout: 5))
            edits.tap()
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
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        func openVoice() {
            app.launch()
            let style = app.buttons.matching(NSPredicate(format: "label CONTAINS 'My Bubbleprint'")).firstMatch
            XCTAssertTrue(style.waitForExistence(timeout: 5))
            style.tap()
            let edits = app.buttons["Saved edits and examples"].firstMatch
            XCTAssertTrue(edits.waitForExistence(timeout: 5))
            edits.tap()
        }
        app.launchEnvironment["SEED_EDITS"] = "1"
        openVoice()
        let group = app.buttons["English · 2 edits"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        let hint = app.staticTexts["Suggest fewer emoji"]
        XCTAssertTrue(hint.waitForExistence(timeout: 4))
        XCTAssertFalse(app.switches["voice.edits"].firstMatch.exists)
        func setLearning(_ enabled: Bool) {
            app.navigationBars.buttons.firstMatch.tap()
            let toggle = app.switches["style.learning"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 4))
            XCTAssertEqual(toggle.value as? String, enabled ? "0" : "1")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
            XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
            app.buttons["Saved edits and examples"].tap()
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
        openVoice()
        let remaining = app.buttons["English · 1 edit"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        remaining.tap()
        XCTAssertTrue(app.buttons["Delete edit"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(hint.exists)
    }
}
