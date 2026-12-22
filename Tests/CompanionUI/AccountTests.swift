import XCTest

@MainActor extension XCUIApplication {
    func openAccountRow() {
        let row = buttons["Account and plan"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(buttons["Home"].firstMatch.waitForExistence(timeout: 5))
    }
}

@MainActor final class AccountTests: XCTestCase {
    let app = XCUIApplication()

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tap(_ text: String) {
        let button = app.buttons[text].firstMatch
        guard button.exists || button.waitForExistence(timeout: 5) else { shot("Missing " + text); XCTFail(app.debugDescription); return }
        if !button.isHittable { app.swipeUp() }
        button.tap()
    }

    private func expandPrivacy() {
        let control = app.descendants(matching: .any)["Privacy and data"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 4))
        if !control.isHittable { app.swipeUp() }
        if !app.buttons["How your data is used"].exists { control.tap() }
        XCTAssertTrue(app.buttons["How your data is used"].waitForExistence(timeout: 4))
    }

    private func refreshAllowance() {
        let control = app.buttons["allowance.refresh"].firstMatch
        if control.exists {
            if !control.isHittable { app.swipeDown() }
            control.tap()
        } else {
            tap("Refresh allowance")
        }
    }

    private func openAccount(_ scenario: String) {
        continueAfterFailure = false
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = scenario + "-" + UUID().uuidString.lowercased() + ".invalid"
        app.launch()
        app.openAccountRow()
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout: 5), app.debugDescription)
        checkNotice()
        shot("BeforeSignIn")
        tap("Simulate sign-in")
        XCTAssertTrue(consent.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Reply requests, 3 of 10 left"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["allowance.refresh"].firstMatch.label.hasPrefix("Resets at "))
        XCTAssertEqual(consent.value as? String, "1")
        // Each scenario starts with help off and makes its own choice.
        toggleConsent(false)
        assertNoSales()
        shot("Account")
    }

    /// Signing in here turns on AI help, so the explanation must come first.
    private func checkNotice() {
        let notice = app.staticTexts["account.aiNotice"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5), app.debugDescription)
        for term in ["turns on AI help", "drafts", "copied or selected text", "screenshots", "OpenAI", "turn it off"] {
            XCTAssertTrue(notice.label.contains(term), term)
        }
    }

    private var consent: XCUIElement { app.switches["AI help"].firstMatch }

    private func toggleConsent(_ enabled: Bool, approve: Bool = true) {
        if !consent.isHittable { app.swipeDown() }
        XCTAssertTrue(consent.isHittable)
        if enabled {
            let disclosure = app.staticTexts.matching(NSPredicate(format:
                "label CONTAINS[c] 'drafts' AND label CONTAINS 'copied' AND label CONTAINS 'selected text' AND label CONTAINS 'screenshots' AND label CONTAINS 'OpenAI'")).firstMatch
            XCTAssertTrue(disclosure.waitForExistence(timeout: 4))
            shot("ConsentChoice")
        }
        let expected = enabled && approve ? "1" : "0"
        let changed = NSPredicate(format: "value == %@", expected)
        var result = XCTWaiter.Result.timedOut
        if !enabled || approve {
            // The list can still be settling after returning from Privacy. A
            // tap during that scroll is dropped, so retry once after it stops.
            for _ in 0..<2 where result != .completed {
                RunLoop.current.run(until: Date().addingTimeInterval(0.6))
                consent.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
                XCTAssertFalse(app.buttons["Turn on"].exists)
                result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: consent)], timeout: 4)
            }
        } else {
            result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: consent)], timeout: 4)
        }
        guard result == .completed else { shot("SwitchFailure"); XCTFail(app.debugDescription); return }
    }

    private func assertNoSales() {
        let terms = NSPredicate(format: "label CONTAINS[c] 'subscri' OR label CONTAINS[c] 'purchase' OR label CONTAINS[c] 'Plus' OR label CONTAINS[c] 'NextBubble Pro'")
        XCTAssertFalse(app.buttons.matching(terms).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(terms).firstMatch.exists)
    }

    func testSharedNetworkLimitAndPrivacyBeforeSignIn() {
        continueAfterFailure = false
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "limited-" + UUID().uuidString.lowercased() + ".invalid"
        app.launch()
        app.openAccountRow()
        let warning = app.staticTexts["Too many sign-in requests from this network. Try again in a minute."]
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertFalse(consent.exists)
        shot("NetworkLimit")
        tap("Try connecting again")
        tap("Simulate sign-in")
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertFalse(consent.exists)
        expandPrivacy()
        tap("How your data is used")
        XCTAssertTrue(app.staticTexts["Live replies are off"].waitForExistence(timeout: 5))
        tap("What NextBubble keeps")
        XCTAssertTrue(app.staticTexts["Sign-in attempts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'every minute'")).firstMatch.exists)
        let retention = app.staticTexts.matching(NSPredicate(format:"label CONTAINS '48 hours'")).firstMatch
        if !retention.exists || !retention.isHittable { app.swipeUp() }
        XCTAssertTrue(retention.waitForExistence(timeout: 4))
        XCTAssertTrue(retention.isHittable)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'seven days'")).firstMatch.exists)
        shot("BeforeAccountPrivacy")
        app.navigationBars.buttons.firstMatch.tap()
        checkNotice()
        tap("Simulate sign-in")
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "1")
        XCTAssertFalse(warning.exists)
        assertNoSales()
    }

    func testPrivacyReflectsDeclinedConsent() {
        openAccount("free")
        toggleConsent(true, approve: false)
        expandPrivacy()
        tap("How your data is used")
        XCTAssertTrue(app.staticTexts["Live replies are off"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Live replies allowed"].exists)
        shot("DeclinedSharing")
    }

    func testPrivacyReflectsAutomaticAndRevokedConsent() {
        openAccount("low")
        toggleConsent(true)
        expandPrivacy()
        tap("How your data is used")
        XCTAssertTrue(app.staticTexts["Live replies allowed"].waitForExistence(timeout: 5))
        let automatic = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'new copies' AND label CONTAINS 'paused drafts' AND label CONTAINS 'With live replies on'")).firstMatch
        XCTAssertTrue(automatic.exists)
        XCTAssertTrue(automatic.label.contains("highlighted text"))
        XCTAssertTrue(automatic.label.contains("clear screenshots"))
        shot("CurrentSharing")
        app.navigationBars.buttons.firstMatch.tap()
        toggleConsent(false)
        expandPrivacy()
        tap("How your data is used")
        XCTAssertTrue(app.staticTexts["Live replies are off"].waitForExistence(timeout: 5))
        XCTAssertFalse(automatic.exists)
    }

    func testPersonalUpgradeOffersExplicitErasureAndKeepsHostedLogin() {
        app.launchEnvironment["SEED_PERSONAL"] = "1"
        openAccount("upgrade")
        expandPrivacy()
        let erase = app.buttons["Erase earlier data"].firstMatch
        if !erase.isHittable { app.swipeUp() }
        XCTAssertTrue(erase.waitForExistence(timeout:5))
        erase.tap()
        let warning = app.alerts.staticTexts.matching(NSPredicate(format:"label CONTAINS 'personal API key'")).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout:5))
        XCTAssertFalse(app.debugDescription.contains("fixture-private-key"))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(warning.waitForNonExistence(timeout:5))
        erase.tap()
        app.alerts.buttons["Erase earlier data"].tap()
        XCTAssertTrue(erase.waitForNonExistence(timeout:5))

        app.terminate()
        app.launchEnvironment.removeValue(forKey:"SEED_PERSONAL")
        app.launch()
        app.openAccountRow()
        XCTAssertTrue(consent.waitForExistence(timeout:5))
        XCTAssertEqual(consent.value as? String,"0")
        app.swipeUp()
        XCTAssertTrue(app.buttons["Sign out"].exists)
        expandPrivacy()
        XCTAssertFalse(erase.exists)
        assertNoSales()
    }

    func testExpiredVerificationHidesPaidCountersWhenRefreshFails() {
        openAccount("planexpiry")
        refreshAllowance()
        let paid = app.staticTexts["Reply requests, 91 of 100 left"]
        XCTAssertTrue(paid.waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Refresh to check your current allowance."].waitForExistence(timeout:10))
        XCTAssertFalse(paid.exists)
        XCTAssertTrue(app.staticTexts["NextBubble couldn’t finish. Try again shortly."].waitForExistence(timeout:5))
        refreshAllowance()
        XCTAssertTrue(app.staticTexts["Reply requests, 1 of 10 left"].waitForExistence(timeout:5))
        XCTAssertFalse(paid.exists)
        assertNoSales()
    }

    func testPilotGrantAndExpiry() {
        openAccount("pilot")
        let testerID = app.descendants(matching:.any)["Tester ID"].firstMatch
        let identifier = app.staticTexts["01234567-1234-4567-89ab-cdef12345678"]
        XCTAssertFalse(identifier.exists)
        XCTAssertTrue(testerID.waitForExistence(timeout:5))
        testerID.tap()
        XCTAssertTrue(identifier.waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Share it privately'")).firstMatch.exists)
        testerID.tap()
        XCTAssertTrue(identifier.waitForNonExistence(timeout:5))
        refreshAllowance()
        let granted = app.staticTexts["Reply requests, 91 of 100 left"]
        let notice = app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Free tester access until' AND label CONTAINS 'No charge'")).firstMatch
        XCTAssertTrue(granted.waitForExistence(timeout:5))
        XCTAssertTrue(notice.exists)
        XCTAssertEqual(consent.value as? String, "0")
        assertNoSales()
        shot("TesterAccess")
        refreshAllowance()
        XCTAssertTrue(app.staticTexts["Refresh to check your current allowance."].waitForExistence(timeout:5))
        XCTAssertFalse(granted.exists)
        XCTAssertFalse(notice.exists)
        refreshAllowance()
        XCTAssertTrue(app.staticTexts["Reply requests, 1 of 10 left"].waitForExistence(timeout:5))
        XCTAssertFalse(granted.exists)
        XCTAssertFalse(notice.exists)
        XCTAssertEqual(consent.value as? String, "0")
        assertNoSales()
    }

    func testConsentAndDelete() {
        openAccount("free")
        XCTAssertFalse(app.descendants(matching:.any)["Tester ID"].firstMatch.exists)
        XCTAssertEqual(consent.value as? String, "0")
        toggleConsent(true)
        XCTAssertEqual(consent.value as? String, "1")
        shot("ConsentOn")
        refreshAllowance()
        XCTAssertTrue(app.staticTexts["Reply requests, 1 of 10 left"].waitForExistence(timeout: 5))
        shot("Refresh")
        assertNoSales()
        toggleConsent(false)
        app.swipeUp()
        shot("Delete")
        assertNoSales()
        tap("Delete account")
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 3))
        shot("ConfirmDelete")
        assertNoSales()
        tap("Cancel")
        XCTAssertTrue(app.buttons["Sign out"].exists)
        tap("Delete account")
        tap("Permanently delete account")
        XCTAssertTrue(app.alerts.buttons["Retry deletion"].waitForExistence(timeout: 5))
        shot("DeleteRetry")
        tap("Retry deletion")
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Account deleted. This account’s data was erased from this iPhone."].exists)
        shot("Deleted")
    }

    func testOfflineDeletionSurvivesRelaunchAndRequiresConfirmation() {
        openAccount("offlineerase")
        toggleConsent(true)
        app.swipeUp()
        tap("Delete account")
        tap("Permanently delete account")
        XCTAssertTrue(app.alerts.buttons["Later"].waitForExistence(timeout: 5))
        tap("Later")
        app.terminate()
        app.launchEnvironment["ACCOUNT_RECONNECTED"] = "1"
        app.launch()

        let reminder = app.staticTexts["Account deletion unconfirmed"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 6))
        tap("Review")
        let retry = app.buttons["Try deleting again"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertFalse(consent.exists)
        assertNoSales()
        shot("DeletionReminder")
        retry.tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 4))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(retry.exists)
        retry.tap()
        tap("Permanently delete account")
        XCTAssertTrue(app.staticTexts["Account deleted. This account’s data was erased from this iPhone."].waitForExistence(timeout: 6))
        tap("Home")
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout: 5))
        XCTAssertFalse(reminder.exists)
    }

    func testDismissingDeletionReminderDoesNotRestoreConsent() {
        openAccount("offlineerase")
        toggleConsent(true)
        app.swipeUp()
        tap("Delete account")
        tap("Permanently delete account")
        XCTAssertTrue(app.alerts.buttons["Later"].waitForExistence(timeout: 5))
        tap("Later")
        app.swipeDown()
        tap("Dismiss reminder")
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "0")
        XCTAssertFalse(app.buttons["Try deleting again"].exists)
        app.terminate()
        app.launch()
        app.openAccountRow()
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "0")
        XCTAssertFalse(app.buttons["Try deleting again"].exists)
    }

    func testSetupReturnsToUnconfirmedDeletionBeforeModeChoice() {
        openAccount("offlineerase")
        app.swipeUp()
        tap("Delete account")
        tap("Permanently delete account")
        XCTAssertTrue(app.alerts.buttons["Later"].waitForExistence(timeout: 5))
        tap("Later")
        app.terminate()
        app.launchEnvironment["SETUP_FIXTURE"] = "shared"
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Account deletion unconfirmed"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Turn on AI help?"].exists)
        tap("Review")
        XCTAssertTrue(app.buttons["Try deleting again"].waitForExistence(timeout: 5))
        tap("Dismiss reminder")
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "0")
        tap("Home")
        XCTAssertTrue(app.staticTexts["AI help is off."].waitForExistence(timeout: 5))
    }

    private func openQuotaNotice(_ scenario: String, _ title: String) -> XCUIElement {
        openAccount("quota-" + scenario)
        toggleConsent(true)
        app.terminate()
        app.launch()
        let row = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:8), app.debugDescription)
        return row
    }

    func testUnverifiedAccessIsNotADailyLimit() {
        let row = openQuotaNotice("unverified", "Check your allowance")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS 'Daily limit'")).firstMatch.exists)
        row.tap()
        XCTAssertTrue(app.staticTexts["Free limits apply until access is verified."].waitForExistence(timeout:5))
        assertNoSales()
    }

    func testGuidanceLimitWithRepliesLeft() {
        let row = openQuotaNotice("guidance", "Daily limit reached for Think it through")
        XCTAssertTrue(row.label.contains("Resets at"))
        row.tap()
        XCTAssertTrue(app.staticTexts["Second opinions, 0 of 2 left"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Reply requests, 8 of 10 left"].exists)
        assertNoSales()
    }

    func testTranslationAndPolishLimitWithAllRepliesLeft() {
        let row = openQuotaNotice("language", "Daily limit reached for language previews")
        row.tap()
        XCTAssertTrue(app.staticTexts["Language previews, 0 of 40 left"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Reply requests, 10 of 10 left"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Rewrite, '")).firstMatch.exists)
        assertNoSales()
    }

    func testExhaustedGuidanceOutranksPendingPreviewAndLowReplies() {
        let row = openQuotaNotice("mixed", "Daily limit reached for Think it through")
        XCTAssertFalse(row.label.contains("language previews"))
        row.tap()
        XCTAssertTrue(app.staticTexts["Language previews, 0 left · 1 pending"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Second opinions, 0 of 2 left"].exists)
        XCTAssertTrue(app.staticTexts["Reply requests, 1 of 10 left"].exists)
    }

    func testPendingLanguagePreviewAndGuidanceRecover() {
        let row = openQuotaNotice("pending", "Language preview in progress")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS 'Daily limit'")).firstMatch.exists)
        XCTAssertTrue(row.waitForNonExistence(timeout:8))
        app.openAccountRow()
        XCTAssertTrue(app.staticTexts["Language previews, 1 of 40 left"].waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Second opinions, 1 of 2 left"].exists)
    }

    func testPendingAllowanceDoesNotClaimDailyLimit() {
        openAccount("held")
        toggleConsent(true)
        app.terminate()
        app.launch()
        let pending = app.buttons.matching(NSPredicate(format:"label CONTAINS 'Reply request in progress'")).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout:8))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label CONTAINS 'Daily limit'")).firstMatch.exists)
        shot("PendingHome")
        pending.tap()
        let row = app.staticTexts["Reply requests, 0 left · 1 pending"]
        XCTAssertTrue(row.waitForExistence(timeout:5))
        XCTAssertTrue(app.staticTexts["Language previews, 20 left · 1 pending"].exists)
        XCTAssertTrue(app.staticTexts["Second opinions, 1 of 2 left"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'A pending use'")).firstMatch.exists)
        XCTAssertTrue(app.buttons["allowance.refresh"].firstMatch.label.hasPrefix("Resets at "))
        assertNoSales()
        shot("PendingAllowance")
        refreshAllowance()
        XCTAssertTrue(app.staticTexts["Reply requests, 1 of 10 left"].waitForExistence(timeout:5))
        XCTAssertFalse(row.exists)
    }

    func testPendingHomeRefreshesWhenReplyReturns() {
        openAccount("released")
        toggleConsent(true)
        app.terminate()
        app.launch()
        let pending = app.buttons.matching(NSPredicate(format:"label CONTAINS 'Reply request in progress'")).firstMatch
        XCTAssertTrue(pending.waitForExistence(timeout:8))
        let available = app.buttons.matching(NSPredicate(format:"label CONTAINS '1 reply request left today'")).firstMatch
        XCTAssertTrue(available.waitForExistence(timeout:8))
        XCTAssertFalse(pending.exists)
        assertNoSales()
    }

    func testPersistedConsentAndSignOut() {
        openAccount("low")
        toggleConsent(true)
        app.terminate()
        app.launch()
        let low = app.buttons.matching(NSPredicate(format: "label CONTAINS '1 reply request left today'")).firstMatch
        XCTAssertTrue(low.waitForExistence(timeout: 8), app.debugDescription)
        shot("LowAllowance")
        low.tap()
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "1")
        app.swipeUp()
        tap("Sign out")
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["You’re signed out."].exists)
        // A new sign-in must explain sharing again, even if this account used AI help before.
        checkNotice()
        tap("Simulate sign-in")
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "1")
        toggleConsent(false)
        toggleConsent(true, approve: false)
        XCTAssertEqual(consent.value as? String, "0")
        toggleConsent(true)
    }

    func testGroupDraftFromPrivateExchange() {
        checkGroupDraft(interrupt:false)
    }

    func testGroupDraftRetryKeepsOnlyApprovedDetails() {
        checkGroupDraft(interrupt:true)
    }

    private func checkGroupDraft(interrupt: Bool) {
        openAccount(interrupt ? "group-retry" : "group")
        toggleConsent(true)
        app.terminate()
        app.launch()
        let capture = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Screenshot ready'")).firstMatch
        XCTAssertTrue(capture.waitForExistence(timeout: 5))
        capture.tap()
        tap("Review screenshot")
        tap("Draft a request for a group")
        XCTAssertFalse(app.buttons["Create group drafts"].isEnabled)
        tap("Correction, Tuesday 2:30 to 4:30")
        tap("Main building front desk")
        tap("Please ask for cover and replies in the group")
        if !interrupt { shot("GroupSelection") }
        tap("Create group drafts")
        if interrupt {
            let error = app.staticTexts["NextBubble couldn’t finish. Try again shortly."]
            XCTAssertTrue(error.waitForExistence(timeout:5))
            XCTAssertTrue(app.buttons["Main building front desk"].isSelected)
            XCTAssertFalse(app.buttons["I have a job interview and need cover"].isSelected)
            XCTAssertFalse(app.buttons["Copy draft"].firstMatch.exists)
            tap("Create group drafts")
            XCTAssertTrue(error.waitForNonExistence(timeout:5))
        }
        XCTAssertTrue(app.buttons["Copy draft"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts["I have a job interview and need cover"].exists)
        if !interrupt { shot("GroupResults") }
        tap("Copy draft")
        XCTAssertTrue(app.staticTexts["Draft copied"].waitForExistence(timeout: 5))
        tap("Close")
        XCTAssertTrue(app.buttons["Try a sample"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
    }

    func testGroupRevocationClosesThePrivateReview() {
        openAccount("group-expired")
        toggleConsent(true)
        app.terminate()
        app.launch()
        let capture = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Screenshot ready'")).firstMatch
        XCTAssertTrue(capture.waitForExistence(timeout: 5))
        capture.tap()
        tap("Review screenshot")
        tap("Draft a request for a group")
        tap("Main building front desk")
        tap("Create group drafts")
        XCTAssertTrue(app.buttons["Back to messages"].waitForNonExistence(timeout:5))
        XCTAssertFalse(app.buttons["I have a job interview and need cover"].exists)
        XCTAssertFalse(app.staticTexts["Private Person"].exists)
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
        XCTAssertTrue(app.buttons["Account and plan"].waitForExistence(timeout: 5))
        XCTAssertFalse(capture.exists)
        let ended = app.staticTexts["Your session ended."]
        XCTAssertTrue(ended.waitForExistence(timeout:5))
        shot("SessionEndedHome")
        tap("Sign in")
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout:5))
    }

    func testLoginExpiresWhileAccountStaysOpen() {
        openAccount("loginexpiry")
        let testerID = app.descendants(matching: .any)["Tester ID"].firstMatch
        let identifier = app.staticTexts["01234567-1234-4567-89ab-cdef12345678"]
        testerID.tap()
        XCTAssertTrue(identifier.waitForExistence(timeout: 3))

        // Stay on the page. No refresh, backgrounding or account request.
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout: 13))
        XCTAssertTrue(app.staticTexts["Your session ended. Sign in again to use live replies."].exists)
        XCTAssertFalse(identifier.exists)
        XCTAssertFalse(testerID.exists)
        XCTAssertFalse(app.staticTexts["Reply requests, 3 of 10 left"].exists)
        XCTAssertFalse(app.buttons["Delete account"].exists)
        XCTAssertFalse(consent.exists)
        assertNoSales()

        checkNotice()
        tap("Simulate sign-in")
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertEqual(consent.value as? String, "1")
        XCTAssertFalse(identifier.exists)
    }

    func testRevocation() {
        openAccount("revoke")
        refreshAllowance()
        XCTAssertTrue(app.buttons["Simulate sign-in"].waitForExistence(timeout: 5))
        XCTAssertFalse(consent.exists)
        XCTAssertTrue(app.staticTexts["Your session ended. Sign in again to use live replies."].exists)
        shot("Revoked")
    }
}
