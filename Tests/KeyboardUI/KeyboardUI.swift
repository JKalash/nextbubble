import XCTest
@MainActor final class KeyboardUI: XCTestCase {
    let app = XCUIApplication()
    func launch(_ scenario: String) {
        continueAfterFailure = false
        app.launchEnvironment = ["LAB_SCENARIO":scenario]
        app.launch()
    }
    func shot(_ name: String) {
        let photo = XCTAttachment(screenshot:app.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }
    func tap(_ text: String) {
        let button = app.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@",text)).firstMatch
        guard button.waitForExistence(timeout:4) else { shot("Missing"+text); XCTFail("Missing "+text); return }
        button.tap()
    }
    func testScreenshot() {
        launch("screen")
        shot("Handoff")
        tap("Review screenshot")
        shot("ReviewKeys")
        tap("Swap speakers")
        XCTAssertEqual(app.buttons.matching(identifier:"Me").count,2)
        tap("Swap speakers")
        tap("Edit message, i finish work at 3")
        app.buttons["Delete"].tap()
        app.buttons["Numbers"].tap()
        app.buttons["5"].tap()
        shot("Correction")
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Edit message, i finish work at 5"].waitForExistence(timeout:3))
        shot("Corrected")
        tap("Suggest reply")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        shot("ScreenReply")
        answer.tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"coffee after 5?")
    }
    func testSpanish() {
        launch("spanish")
        shot("SpanishKeys")
        tap("Next suggestion")
        shot("SpanishNext")
        tap("See replies and guidance")
        shot("SpanishPanel")
        tap("Back to keyboard")
        tap("Help me think it through")
        shot("GuidanceKeys")
    }
    func testEmptyAndShort() {
        launch("empty")
        shot("EmptyKeys")
        tap("Conversation context")
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
        XCTAssertTrue(app.staticTexts["What are you replying to?"].exists)
        shot("EmptyPanel")
        tap("Back to keyboard")
        launch("short")
        shot("MissingQuestion")
        tap("Add context")
        shot("AddContext")
        tap("Add my question")
        for key in ["t","e","a"] { app.buttons[key].tap() }
        shot("MyQuestion")
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        tap("Suggest")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'what kind of tea?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        shot("QuestionReply")
        tap("See replies and guidance")
        tap("Messages in this reply")
        XCTAssertTrue(app.staticTexts["tea"].exists)
        shot("QuestionContext")
    }
    func testOfflineTyping() {
        launch("restricted")
        shot("RestrictedKeys")
        tap("Set up replies")
        XCTAssertTrue(app.staticTexts["Allow Full Access for replies"].waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["Paste message and suggest replies"].exists)
        shot("AccessGuide")
        tap("Keep typing")
        app.buttons["a"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"a")
        let numbers = app.buttons["Numbers"]
        let destination = app.buttons["u"].coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        numbers.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
            .press(forDuration:0.2,thenDragTo:destination)
        XCTAssertEqual(app.staticTexts["composer"].label,"a7")
        app.buttons["b"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"a7b")
    }
}
