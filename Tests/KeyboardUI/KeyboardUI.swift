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
        tap("Suggest reply")
        shot("ScreenReply")
        tap("coffee after 3?")
        XCTAssertEqual(app.staticTexts["composer"].label,"coffee after 3?")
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
        shot("EmptyPanel")
        tap("Back to keyboard")
        launch("short")
        shot("MissingQuestion")
        tap("Add context")
        shot("AddContext")
    }
    func testOfflineTyping() {
        launch("restricted")
        shot("RestrictedKeys")
        app.buttons["a"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"a")
    }
}
