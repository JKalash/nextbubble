import XCTest

// Exercise the compiled sandbox companion with a fictional signed-in account.
// Status checks go only to AccountFixture. Never open Apple or the SDK checkout.
@MainActor final class PurchaseAccountTests: XCTestCase {
    let app = XCUIApplication()

    private func tap(_ title: String) {
        let button = app.buttons[title].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), title)
        if !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private func label(_ prefix: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testAccountRechecksWithoutAnotherCheckout() {
        continueAfterFailure = false
        app.launchArguments = ["-companionSeenDemo", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "sandboxui-" + UUID().uuidString.lowercased() + ".invalid"
        app.launch()
        tap("Settings")
        app.openAccountRow()
        let offers = app.buttons["Check sandbox offers"]
        XCTAssertFalse(offers.exists)
        tap("Simulate sign-in")
        XCTAssertTrue(app.switches["Allow live replies"].firstMatch.waitForExistence(timeout:5))
        app.swipeUp()
        XCTAssertTrue(offers.waitForExistence(timeout:5))
        XCTAssertTrue(app.buttons["Restore purchases"].exists)
        XCTAssertTrue(app.buttons["Manage subscription"].exists)
        tap("Check purchase status")
        XCTAssertTrue(label("Trial ends ").waitForExistence(timeout:5))
        XCTAssertTrue(label("Automatic renewal is off").exists)
        XCTAssertFalse(offers.exists)
        tap("Check purchase status")
        XCTAssertTrue(label("Payment issue. Grace period ends ").waitForExistence(timeout:5))
        XCTAssertFalse(label("Trial ends ").exists)
        XCTAssertFalse(offers.exists)
        tap("Check purchase status")
        XCTAssertTrue(label("We couldn’t verify your subscription").waitForExistence(timeout:5))
        XCTAssertFalse(offers.exists)
        XCTAssertFalse(label("Access verified.").exists)
        XCTAssertFalse(label("No active").exists)
        XCTAssertFalse(label("Annual Pro").exists)
        XCTAssertTrue(app.buttons["Restore purchases"].exists)
        tap("Check purchase status")
        XCTAssertTrue(offers.waitForExistence(timeout:5))
        XCTAssertTrue(label("No active purchase found.").exists)
    }
}
