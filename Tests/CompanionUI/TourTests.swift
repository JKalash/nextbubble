import XCTest

/// Check non-linear navigation of the optional, post-setup discovery screens separately
/// from the required first-run path. No photo, live request or chat is needed.
final class TourTests: FirstRunCase {
    private func openDeck() {
        start("ready")
        tap("tour.skip")
        openFeature("What it can do")
        see("Help as you type.")
    }

    func testBackOutAndReopenAtFirstDemo() {
        openDeck()
        tap("Next")
        see("Copy a message.")
        tap("Home")
        openFeature("What it can do")
        see("Help as you type.")
        XCTAssertFalse(app.staticTexts["Copy a message."].exists)
    }

    func testMeaningAndReplyRemainSeparate() {
        openDeck()
        tap("Copy a message.")
        see("Copied")
        see("Something’s on their mind. Not urgent.")
        see("sure, everything ok?")
        XCTAssertFalse(app.textFields.firstMatch.exists)
    }

    func testTranslationShowsOriginalAlongsidePreview() {
        openDeck()
        tap("Next")
        tap("Next")
        see("¿Nos vemos mañana?")
        see("¡sí! ¿sobre las 7?")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "yes! around 7?")).count, 2)
        XCTAssertFalse(app.buttons["Send"].exists)
    }

    func testDecisionAndSelectionDemos() {
        openDeck()
        tap("Not sure what to say?")
        see("Yes")
        see("Maybe")
        see("No")
        see("can’t this saturday, sorry!")
        tap("Select it. Fix it.")
        see("Shorter")
        see("Warmer")
        see("Clearer")
        see("want to meet up next week?")
        tap("Help as you type.")
        see("wait are you still free saturday?")
    }

    func testSwipeInBothDirectionsWithLargerText() {
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXL"]
        openDeck()
        app.swipeLeft()
        see("Copy a message.")
        app.swipeRight()
        see("Help as you type.")
        shot("DemoLarge")
        XCTAssertTrue(button("Next").isHittable)
    }

    func testDismissAndRestartScreenshotDemoWithoutSharingAnything() {
        start("ready")
        tap("tour.skip")
        openFeature("Share a screenshot")
        see("“Yeah” to what?")
        tap("Take a screenshot")
        tap("Screenshot preview")
        see("iOS share sheet · simulated")
        tap("Home")
        XCTAssertFalse(app.buttons["Screenshot ready"].exists)
        openFeature("Share a screenshot")
        see("One message isn’t always enough.")
        XCTAssertFalse(app.staticTexts["Now it sees the chat."].exists)
    }

    func testOnlyWelcomeCanSkip() {
        start()
        button("tour.skip")
        tap("maya.start")
        see("Maya")
        XCTAssertFalse(app.buttons["tour.skip"].exists)
        XCTAssertFalse(app.buttons["Next"].exists)
        type("  ", into: "maya.message")
        XCTAssertFalse(button("maya.send").isEnabled)
    }
}
