import XCTest

@MainActor final class OpeningTests: XCTestCase {
    let app = XCUIApplication()

    private func start(_ scene: String? = nil, large: Bool = false) {
        continueAfterFailure = false
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["SETUP_FIXTURE"] = "missing"
        app.launchEnvironment["TOUR_PAGE"] = "0"
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"] }
        app.launch()
        XCTAssertTrue(app.buttons["preview.lucia"].waitForExistence(timeout: 6))
        if let scene {
            tap("preview." + scene)
            tap("preview.copy")
        }
    }

    private func tap(_ id: String, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), id, line: line)
        XCTAssertTrue(button.isEnabled, id, line: line)
        button.tap()
    }

    private var draft: XCUIElement { app.descendants(matching: .any)["preview.draft"].firstMatch }

    private func shot(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.45))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = name
        capture.lifetime = .keepAlways
        add(capture)
    }

    func testSpanishPreviewKeepsBothChoices() {
        start()
        shot("Situations")
        tap("preview.lucia")
        tap("preview.copy")
        tap("maybe saturday instead?")
        XCTAssertTrue(app.staticTexts["Maybe Saturday instead?"].waitForExistence(timeout: 5))
        shot("SpanishPreview")
        tap("preview.apply")
        XCTAssertEqual(draft.value as? String, "quizá el sábado mejor?")
        tap("preview.undo")
        XCTAssertEqual(draft.value as? String, "maybe saturday instead?")
        tap("preview.keep")
        tap("preview.send")
        tap("preview.more")
        XCTAssertTrue(app.staticTexts["me apetece verte 🙂"].waitForExistence(timeout: 5))
        draft.tap()
        draft.typeText("same")
        tap("preview.send")
        XCTAssertTrue(app.buttons["Put it in my keyboard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["preview.more"].exists)
        shot("SecondTurn")
        tap("Put it in my keyboard")
        XCTAssertTrue(app.staticTexts["Add NextBubble to your keyboards"].waitForExistence(timeout: 5))
    }

    func testSpeakerAndPrivacyBeforeContext() {
        start("sam")
        tap("sam.screenshot")
        tap("sam.share")
        tap("sam.nextbubble")
        XCTAssertTrue(app.buttons["sam.use"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sam.use"].isEnabled)
        tap("sam.speaker")
        XCTAssertFalse(app.buttons["sam.use"].isEnabled)
        tap("sam.private")
        shot("SamReview")
        tap("sam.use")
        XCTAssertTrue(app.buttons["sam.hiking"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["sam.work"].exists)
        shot("SamContext")
        tap("sam.neither")
        tap("sam.insert")
        XCTAssertFalse((draft.value as? String ?? "").contains("4471"))
        tap("preview.send")
        tap("Try another situation")
        XCTAssertTrue(app.buttons["preview.dani"].waitForExistence(timeout: 5))
    }

    func testDecisionBeforeIdeasAndEditingBeforeSend() {
        start("dani")
        XCTAssertFalse(app.buttons["dani.insert"].exists)
        tap("dani.no")
        shot("DaniIntent")
        tap("dani.next")
        tap("dani.previous")
        tap("dani.insert")
        XCTAssertEqual(draft.value as? String, "sorry, i can’t this saturday")
        // A second tap can select and replace the final word. Tap once at the trailing edge.
        draft.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        draft.typeText(" love")
        XCTAssertEqual(draft.value as? String, "sorry, i can’t this saturday love")
        tap("preview.send")
        XCTAssertTrue(app.staticTexts["You made it your own."].waitForExistence(timeout: 5))
        shot("DaniEdited")
        tap("Start my own chat")
        XCTAssertTrue(app.buttons["A match in Madrid"].waitForExistence(timeout: 6))
    }

    func testExploreBeforeSetup() {
        start(large: true)
        shot("WelcomeLarge")
        tap("Just look around first")
        XCTAssertTrue(app.buttons["Finish setup"].waitForExistence(timeout: 5))
        shot("ExploreHome")
        tap("What it knows")
        XCTAssertTrue(app.buttons["Practice a conversation"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Forget all automatic learning"].exists)
    }
}
