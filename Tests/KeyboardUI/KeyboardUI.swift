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
        guard button.exists || button.waitForExistence(timeout:4) else { shot("Missing"+text); XCTFail("Missing "+text); return }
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
    func testAlreadyTyping() {
        launch("rewrite")
        XCTAssertTrue(app.buttons["Polish draft"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Suggest reply"].exists)
        shot("DraftActions")
        tap("Polish draft")
        tap("Review draft")
        XCTAssertTrue(app.staticTexts["Text to replace"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"um can we can we meet?")
        shot("DraftReview")
        tap("Replace text")
        XCTAssertEqual(app.staticTexts["composer"].label,"can we meet?")
        shot("DraftUsed")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,"um can we can we meet?")
        launch("draft")
        tap("Translate draft")
        tap("Review draft")
        XCTAssertTrue(app.staticTexts["Spanish"].exists)
        XCTAssertTrue(app.staticTexts["¿Quedamos mañana?"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        shot("DraftTranslated")
        tap("Back")
        tap("Cancel preview")
        XCTAssertTrue(app.buttons["Polish draft"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
    }
    func testHighlightedDraft() {
        launch("highlight")
        shot("SelectionTools")
        tap("Translate selection to Spanish")
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        shot("SelectionPreview")
        tap("Replace selection")
        XCTAssertEqual(app.staticTexts["composer"].label,"¿Quedamos mañana?")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        launch("dictated")
        tap("Polish selection")
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout:4))
        shot("Polished")
        tap("Replace selection")
        XCTAssertEqual(app.staticTexts["composer"].label,"can we meet?")
    }
    func testForeignSelection() {
        launch("foreign")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS '¿A qué hora?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:5))
        XCTAssertEqual(app.staticTexts["composer"].label,"¿Estás libre mañana?")
        shot("HighlightedReply")
        tap("See replies and guidance")
        XCTAssertTrue(app.buttons["Replace selection with translation"].waitForExistence(timeout:3))
        shot("HighlightedMeaning")
        tap("Replace selection with translation")
        XCTAssertEqual(app.staticTexts["composer"].label,"Are you free tomorrow?")
    }
    func testEmoji() {
        launch("restricted")
        tap("Emoji")
        shot("EmojiFaces")
        app.buttons["emoji-Faces-0"].tap()
        tap("Hearts")
        app.buttons["emoji-Hearts-0"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"😂❤️")
        shot("EmojiHearts")
        app.buttons["Delete"].tap()
        tap("Letters")
        app.buttons["a"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"😂a")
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
