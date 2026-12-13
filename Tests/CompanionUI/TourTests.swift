import XCTest

@MainActor final class TourTests: XCTestCase {
    let app = XCUIApplication()

    private func launch(_ page: Int = 0) {
        continueAfterFailure = false
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["SETUP_FIXTURE"] = "missing"
        app.launchEnvironment["TOUR_PAGE"] = String(page)
        app.launch()
    }

    private func phase(_ name: String, line: UInt = #line) {
        let marker = app.descendants(matching: .any)["tour.phase." + name].firstMatch
        XCTAssertTrue(marker.exists || marker.waitForExistence(timeout: 8), name, line: line)
    }

    private func tap(_ id: String, line: UInt = #line) {
        let button = app.buttons["tour." + id]
        XCTAssertTrue(button.exists || button.waitForExistence(timeout: 5), id, line: line)
        XCTAssertTrue(button.isEnabled, id, line: line)
        button.tap()
    }

    private func shot(_ name: String) {
        // Capture the settled sheet instead of the incoming slide.
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func copyMessage() {
        phase("copy")
        tap("bubble")
        phase("menu")
        tap("copy")
        phase("thinking")
        phase("browse")
    }

    private func pick() {
        tap("idea")
        phase("inserted")
    }

    private func send() {
        tap("send")
        phase("won")
        // SwiftUI publishes the controls before the 500 ms slide finishes.
        // Tapping Replay while the sheet is moving can miss its final frame.
        RunLoop.current.run(until: Date().addingTimeInterval(0.55))
    }

    func testWelcomeAndNoor() {
        launch()
        XCTAssertTrue(app.buttons["preview.lucia"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["preview.sam"].exists)
        XCTAssertTrue(app.buttons["preview.dani"].exists)
        shot("TourWelcome")
        app.buttons["Show me how it works"].tap()
        phase("arrive")
        XCTAssertFalse(app.buttons["tour.skip"].exists)
        copyMessage()
        XCTAssertFalse(app.buttons["tour.idea"].isEnabled)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Three practice replies")).firstMatch.exists)
        shot("TourNoor")
        tap("nextIdea")
        XCTAssertFalse(app.buttons["tour.idea"].isEnabled)
        tap("nextIdea")
        tap("prev")
        pick()
        XCTAssertTrue(app.staticTexts["tour.draft"].label.contains("one drink"))
        send()
        shot("TourWin")
        tap("next")
        phase("arrive")
        phase("quiz")
        tap("option.1")
        XCTAssertTrue(app.staticTexts["Spot on. Now let’s make sure, the way you will in real life."].exists)
    }

    func testMarta() {
        launch(2)
        phase("quiz")
        XCTAssertFalse(app.buttons["tour.check"].exists)
        XCTAssertFalse(app.staticTexts["Could you water Dani’s plants on Saturday? I’ll leave the keys with the doorman."].exists)
        shot("TourGuess")
        tap("option.0")
        XCTAssertTrue(app.staticTexts["Not quite, and that’s exactly when NextBubble helps."].exists)
        tap("check")
        copyMessage()
        tap("nextIdea")
        shot("TourMarta")
        pick()
        XCTAssertEqual(app.staticTexts["tour.draft"].label, "sí! cuánta agua necesitan?")
        send()
        tap("next")
        phase("choose")
    }

    func testDraft() {
        launch(3)
        phase("choose")
        tap("option.1")
        phase("typing")
        phase("thinking")
        phase("preview")
        let draft = app.staticTexts["tour.draft"]
        let english = "i’ll send you a photo when they’re done!"
        XCTAssertEqual(draft.label, english)
        shot("TourDraft")
        tap("use")
        phase("used")
        XCTAssertEqual(draft.label, "te mando una foto cuando termine!")
        tap("undo")
        phase("preview")
        XCTAssertEqual(draft.label, english)
        tap("keep")
        phase("used")
        XCTAssertEqual(draft.label, english)
        send()
        tap("replay")
        phase("choose")
        tap("option.0")
        phase("preview")
        tap("use")
        send()
        tap("next")
        phase("arrive")
        phase("copy")
    }

    func testSam() {
        launch(4)
        phase("copy")
        tap("bubble")
        phase("ask")
        tap("option.1")
        phase("stuck")
        tap("screenshot")
        phase("shot")
        tap("thumbnail")
        phase("share")
        shot("TourShare")
        tap("share")
        phase("review")
        shot("TourSam")
        let confirm = app.buttons["tour.confirm"]
        XCTAssertFalse(confirm.isEnabled)
        tap("line.0")
        XCTAssertFalse(confirm.isEnabled)
        tap("line.2")
        tap("confirm")
        phase("browse")
        pick()
        send()
        tap("next")
        phase("arrive")
        phase("ask")
    }

    func testAlexAndRecap() {
        launch(5)
        phase("ask")
        XCTAssertFalse(app.buttons["tour.bulb"].exists)
        tap("option.2")
        phase("guessed")
        phase("thinking")
        phase("browse")
        XCTAssertFalse(app.buttons["tour.idea"].isEnabled)
        tap("bulb")
        phase("opinion")
        shot("TourAlex")
        tap("opinion")
        phase("browse")
        pick()
        send()
        tap("next")
        let setup = app.buttons["Set up my keyboard"]
        XCTAssertTrue(setup.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["About 3 minutes. We check every step with you."].waitForExistence(timeout: 4))
        shot("TourRecap")
        setup.tap()
        XCTAssertTrue(app.staticTexts["Add NextBubble to your keyboards"].waitForExistence(timeout: 5))
    }

    func testResumeLessonWithLargerText() {
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        launch()
        app.buttons["Show me how it works"].tap()
        phase("copy")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "TOUR_PAGE")
        app.launch()
        phase("copy")
        XCTAssertFalse(app.buttons["tour.skip"].exists)
        tap("bubble")
        tap("copy")
        phase("browse")
        XCTAssertTrue(app.buttons["tour.nextIdea"].isHittable)
    }

    func testOnlyWelcomeCanSkip() {
        launch(1)
        tap("close")
        tap("skip")
        XCTAssertTrue(app.staticTexts["Add NextBubble to your keyboards"].waitForExistence(timeout: 5))
    }
}
