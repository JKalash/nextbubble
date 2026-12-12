import XCTest
@MainActor final class UX: XCTestCase {
    let app = XCUIApplication()
    func launch(_ home: Bool) {
        continueAfterFailure = false
        app.launchArguments = ["-companionSeenDemo", home ? "YES" : "NO"]
        app.launch()
    }
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func tap(_ text: String) {
        let item = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
        guard item.waitForExistence(timeout: 5) else { shot("missing" + text); XCTFail(app.debugDescription); return }
        item.tap()
    }
    func testFirstShareBeforeSetup() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "firstshare-" + UUID().uuidString.lowercased() + ".invalid"
        launch(false)
        XCTAssertTrue(app.buttons["Screenshot ready"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["In Spanish"].exists)
        XCTAssertFalse(app.staticTexts["Private contact"].exists)
        XCTAssertFalse(app.staticTexts["Coffee at six?"].exists)
        shot("FirstShare")
        tap("Screenshot ready")
        tap("Review screenshot")
        XCTAssertTrue(app.staticTexts["Reply to “Coffee at six?”"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Draft a request for a group"].exists)
        tap("Finish review")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'sign in and share'")).firstMatch.waitForExistence(timeout: 4))
        shot("FirstShareOffline")
        tap("Continue setup")
        XCTAssertTrue(app.staticTexts["Set up your keyboard"].waitForExistence(timeout: 5))
        tap("Screenshot ready")
        tap("Discard capture")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Set up your keyboard"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Screenshot ready"].exists)
        tap("Finish later")
        XCTAssertTrue(app.buttons["Try a sample"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
    }

    func testPracticeAndLiveChecksAreSeparate() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "setupcheck-" + UUID().uuidString.lowercased() + ".invalid"
        launch(true)
        tap("Finish keyboard setup")
        let manual = app.staticTexts["Try Paste"]
        XCTAssertTrue(manual.waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["Add NextBubble"].value as? String,"Checked")
        XCTAssertEqual(manual.value as? String,"Step 3")
        XCTAssertEqual(app.staticTexts["Sign in with Apple"].value as? String,"Step 4")
        XCTAssertEqual(app.staticTexts["Allow live replies"].value as? String,"Step 5")
        shot("ManualSetup")
        tap("When I copy")
        XCTAssertEqual(app.staticTexts["Check automatic paste"].value as? String,"Checked")
        XCTAssertTrue(app.staticTexts["The keyboard picked up a sample automatically."].exists)
        tap("Only when I tap")
        XCTAssertEqual(manual.value as? String,"Step 3")
        tap("Try the keyboard")
        XCTAssertTrue(app.staticTexts["Offline samples"].waitForExistence(timeout:4))
        XCTAssertFalse(app.staticTexts["Sample pasted"].exists)
        XCTAssertFalse(app.staticTexts["Sample picked up automatically"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        tap("Continue to sign-in")
        tap("Simulate sign-in")
        let consent = app.switches["Allow live replies"].firstMatch
        XCTAssertTrue(consent.waitForExistence(timeout:5))
        XCTAssertEqual(consent.value as? String,"0")
        app.navigationBars.buttons.firstMatch.tap()
        tap("Only when I tap")
        XCTAssertEqual(app.staticTexts["Sign in with Apple"].value as? String,"Checked")
        XCTAssertEqual(app.staticTexts["Allow live replies"].value as? String,"Step 5")
        tap("Choose what to share")
        XCTAssertTrue(consent.waitForExistence(timeout:4))
        consent.coordinate(withNormalizedOffset:CGVector(dx:0.92,dy:0.5)).tap()
        let enabled = XCTNSPredicateExpectation(predicate:NSPredicate(format:"value == '1'"),object:consent)
        XCTAssertEqual(XCTWaiter.wait(for:[enabled],timeout:4),.completed)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Account and allowance"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["Allow live replies"].value as? String,"Checked")
        XCTAssertEqual(manual.value as? String,"Step 3")
        shot("LiveSetup")
    }

    func testNewStories() {
        launch(false)
        tap("In Spanish")
        XCTAssertTrue(app.staticTexts["Want to meet up later? No pressure."].exists)
        shot("Spanish")
        tap("a qué hora")
        XCTAssertTrue(app.staticTexts["¿a qué hora?"].exists)
        tap("Mixed signals")
        XCTAssertTrue(app.staticTexts["Your draft"].exists)
        tap("Help me think it through")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'consistency matters'")).firstMatch.waitForExistence(timeout: 3))
        shot("Advice")
        tap("Back to keys")
        tap("has anything changed")
        XCTAssertTrue(app.buttons["Clear draft"].exists)
    }
    func testDemo() {
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "freshsetup-" + UUID().uuidString.lowercased() + ".invalid"
        launch(false)
        shot("FirstLaunch")
        tap("Try 5 pm")
        shot("FinishAtFive")
        tap("can we do after 5")
        app.buttons["x"].tap()
        XCTAssertTrue(app.staticTexts["can we do after 5? still at workx"].exists)
        tap("Send only")
        tap("Try again")
        tap("Set up my keyboard")
        XCTAssertTrue(app.staticTexts["Set up your keyboard"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["Choose when to suggest"].value as? String, "Step 1")
        XCTAssertFalse(app.buttons["Try the keyboard"].exists)
        shot("Setup")
        tap("Only when I tap")
        XCTAssertTrue(app.buttons["Try the keyboard"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["Add NextBubble"].value as? String, "Step 2")
        XCTAssertEqual(app.staticTexts["Try Paste"].value as? String, "Step 3")
        shot("FreshSetup")
    }
    func testHome() {
        launch(true)
        shot("Home")
        tap("Try a sample")
        XCTAssertTrue(app.buttons["Use this context"].waitForExistence(timeout: 5))
        shot("Review")
        tap("Use this context")
        tap("Try a reply with this context")
        tap("which café")
        XCTAssertTrue(app.buttons["Clear draft"].exists)
    }
    func testHostedAccountUnavailable() {
        launch(true)
        tap("Settings")
        tap("Account and allowance")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'configured in this build'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.secureTextFields.firstMatch.exists)
        XCTAssertFalse(app.buttons["Subscribe"].exists)
        shot("OfflineAccount")
    }
}
