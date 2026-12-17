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

    private func showOffers(_ eligibility: String) {
        continueAfterFailure = false
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "sandboxui-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["FIXTURE_ELIGIBILITY"] = eligibility
        app.launch()
        app.openAccountRow()
        tap("Simulate sign-in")
        XCTAssertTrue(app.switches["AI help"].firstMatch.waitForExistence(timeout: 5))
        if !app.buttons["Try Pro"].firstMatch.isHittable { app.swipeUp() }
        tap("Try Pro")
        XCTAssertTrue(app.buttons["plan.month"].waitForExistence(timeout: 6))
    }

    private func verifyPlan(_ id: String, price: String, trial: Bool) {
        XCTAssertTrue(app.buttons[id].isSelected)
        XCTAssertTrue(app.descendants(matching: .any)["subscription.offer.dailyLimits"].firstMatch.exists)
        let terms = app.descendants(matching: .any)["subscription.offer.terms"].firstMatch
        XCTAssertTrue(terms.waitForExistence(timeout: 4))
        XCTAssertTrue(terms.label.contains(price), terms.label)
        XCTAssertEqual(terms.label.contains("Free for 1 week"), trial)
        XCTAssertTrue(app.buttons[trial ? "Test free trial" : "Test subscription"].exists)
        XCTAssertFalse(app.buttons[trial ? "Test subscription" : "Test free trial"].exists)
        XCTAssertTrue(label("Renews automatically").exists)
    }

    func testTrialOnlyAppearsOnEligibleAnnualAndDismisses() {
        showOffers("eligible")
        verifyPlan("plan.year", price: "39,99 € every 1 year", trial: true)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", "Language previews, Free 40, Pro 300")).firstMatch.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "NextBubblePlans"
        shot.lifetime = .keepAlways
        add(shot)
        tap("plan.month")
        verifyPlan("plan.month", price: "4,99 € every 1 month", trial: false)
        tap("plan.year")
        verifyPlan("plan.year", price: "39,99 € every 1 year", trial: true)
        tap("Not now")
        XCTAssertTrue(app.buttons["Try Pro"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["plan.year"].exists)
    }

    func testSubscriptionOnlyOfferHasNoFreeQuotaPromise() {
        app.launchEnvironment["FIXTURE_PRO_REQUIRED"] = "1"
        showOffers("eligible")
        XCTAssertTrue(app.buttons["plan.year"].isSelected)
        let terms = app.descendants(matching: .any)["subscription.offer.terms"].firstMatch
        XCTAssertTrue(terms.label.contains("39,99 €"), terms.label)
        XCTAssertTrue(terms.label.contains("0,00 €"), terms.label)
        XCTAssertFalse(label("Every feature stays on Free").exists)
        XCTAssertFalse(app.staticTexts["Free"].exists)
        tap("plan.month")
        XCTAssertTrue(terms.label.contains("4,99 €"), terms.label)
        XCTAssertFalse(terms.label.contains("0,00 €"))
        tap("plan.year")
        XCTAssertTrue(app.buttons["subscription.offer.buy"].label.contains("trial"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "NextBubbleTrialOnly"
        shot.lifetime = .keepAlways
        add(shot)
        tap("Not now")
        XCTAssertTrue(app.buttons["Try Pro"].waitForExistence(timeout: 4))
        XCTAssertFalse(label("Free limits apply").exists)
    }

    private func launchPractice(active: Bool = false, language: String = "en", start: String = "Try a reply",
                                reader: String? = nil) {
        continueAfterFailure = false
        app.launchArguments = ["-firstRun.v2.done", "NO", "-onboardingSetupActive", "NO",
                               "-AppleLanguages", "(\(language))"]
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "sandboxui-" + UUID().uuidString.lowercased() + ".invalid"
        app.launchEnvironment["FIXTURE_TRIAL_FIRST"] = "1"
        app.launchEnvironment["SETUP_TRIAL"] = UUID().uuidString
        app.launchEnvironment["FIXTURE_PRO_REQUIRED"] = "1"
        app.launchEnvironment["FIXTURE_ELIGIBILITY"] = "both"
        if active { app.launchEnvironment["FIXTURE_ACTIVE_TRIAL"] = "1" }
        app.launch()
        if let reader {
            tap("account.explanationLanguage")
            tap(reader)
        }
        tap(start)
    }

    func testSpanishReaderInEnglishTrial() {
        launchPractice(reader: "Español")
        XCTAssertTrue(label("Choose a sample reply.").waitForExistence(timeout: 5))
        tap("el sábado no puedo, quizá el domingo?")
        tap("Write it in English")
        XCTAssertTrue(label("can’t sat, maybe sunday?").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["See Pro plans"].waitForExistence(timeout: 6))
    }

    func testReaderLanguageSurvivesSignInAndProfileSwitch() {
        app.launchEnvironment["TRIAL_READER_CHECK"] = "seed"
        launchPractice(active: true, reader: "Español")
        tap("quién más viene?")
        tap("Write it in English")
        tap("See Pro plans")
        tap("first.signIn.apple")
        XCTAssertTrue(app.switches["plans.learn"].firstMatch.waitForExistence(timeout: 8))
        app.terminate()
        app.launchEnvironment["TRIAL_READER_CHECK"] = "verify"
        app.launch()
        XCTAssertTrue(label("Try the keyboard.").waitForExistence(timeout: 6))
    }

    func testEnglishReaderInSpanishTrial() {
        launchPractice(language: "es", start: "Probar una respuesta", reader: "English")
        XCTAssertTrue(label("Elige un ejemplo de respuesta.").waitForExistence(timeout: 5))
        tap("who else is coming?")
        tap("Escribir en español")
        XCTAssertTrue(label("quién más viene?").waitForExistence(timeout: 5))
    }

    func testSpanishOfflinePracticeKeepsSundayTentative() {
        launchPractice(language: "es", start: "Probar una respuesta")
        tap("el sábado no puedo, quizá el domingo?")
        tap("Escribir en inglés")
        XCTAssertTrue(label("can’t sat, maybe sunday?").waitForExistence(timeout: 5))
    }

    func testFrenchPracticeAndTrialTerms() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        app.launchEnvironment["FIXTURE_FRENCH_PRACTICE"] = "1"
        launchPractice(language: "fr", start: "Essayer une réponse")
        tap("qui d’autre vient ?")
        tap("Écrire en anglais")
        XCTAssertTrue(label("who else is coming?").waitForExistence(timeout: 8))
        tap("Voir les offres Pro")
        let login = app.buttons["first.signIn.apple"]
        XCTAssertTrue(login.waitForExistence(timeout: 8))
        login.tap()
        let buy = app.buttons["subscription.offer.buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 8))
        for plan in ["plan.month", "plan.year"] {
            tap(plan)
            XCTAssertTrue(buy.label.contains("7 jours"), buy.label)
        }
    }

    private func startPractice(active: Bool = false) {
        launchPractice(active: active)
        tap("who else is coming?")
        tap("Write it in Spanish")
        XCTAssertTrue(label("quién más viene?").waitForExistence(timeout: 4))
        tap("See Pro plans")
        tap("first.signIn.apple")
    }

    func testSlowChallengeKeepsOneRequestAndRecovers() {
        app.launchEnvironment["FIXTURE_SLOW_LOGIN"] = "1"
        launchPractice()
        tap("who else is coming?")
        tap("Write it in Spanish")
        tap("See Pro plans")
        let slow = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "Still connecting")).firstMatch
        XCTAssertTrue(slow.waitForExistence(timeout: 7))
        XCTAssertTrue(app.buttons["first.signIn.later"].isHittable)
        XCTAssertTrue(app.buttons["first.signIn.apple"].waitForExistence(timeout: 7))
        XCTAssertFalse(slow.exists)
    }

    func testCheckoutRelaunchRequiresNewRequest() {
        startPractice()
        XCTAssertTrue(app.buttons["plan.year"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["See Pro plans"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["plan.year"].exists)
        tap("See Pro plans")
        XCTAssertTrue(app.buttons["plan.year"].waitForExistence(timeout: 8))
    }

    private func writePracticeReply() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        launchPractice(active: true)
        let field = app.descendants(matching: .any)["plans.practice.reply"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("maybe later")
        tap("Write it in Spanish")
    }

    func testPracticeBlocksCodeUntilEditedWithoutSpendingTheTry() {
        app.launchEnvironment["PRACTICE_FIXTURE"] = "1"
        launchPractice(active: true)
        let field = app.descendants(matching: .any)["plans.practice.reply"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("maybe later 123456")
        let warning = app.staticTexts["plans.practice.warning"]
        XCTAssertTrue(warning.waitForExistence(timeout: 4))
        let send = app.buttons["Write it in Spanish"]
        XCTAssertFalse(send.isEnabled)
        XCTAssertTrue((field.value as? String)?.contains("123456") == true)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        XCTAssertFalse(warning.exists)
        tap("Write it in Spanish")
        XCTAssertTrue(label("igual luego").waitForExistence(timeout: 8))
    }

    func testPracticeLimitPreservesDraftUntilChoosingExample() {
        app.launchEnvironment["PRACTICE_LIMIT"] = "1"
        writePracticeReply()
        XCTAssertTrue(app.staticTexts["practice.unavailable"].waitForExistence(timeout: 8))
        XCTAssertTrue(label("maybe later").exists)
        XCTAssertFalse(label("OFFLINE EXAMPLE").exists)
        tap("Show an offline example")
        XCTAssertTrue(label("OFFLINE EXAMPLE").waitForExistence(timeout: 4))
        XCTAssertFalse(label("maybe later").exists)
    }

    private func verifyLearningOnRelaunch(_ expected: String) {
        tap("Next: add the keyboard")
        XCTAssertTrue(label("Add the keyboard.").waitForExistence(timeout: 5))
        app.terminate()
        app.launchEnvironment["VERIFY_TRIAL_LEARNING"] = expected
        app.launch()
        XCTAssertTrue(label("Try the keyboard.").waitForExistence(timeout: 6))
    }

    func testManageTrialRefreshesRenewalDuringSetup() {
        app.launchEnvironment["FIXTURE_CANCEL_RENEWAL"] = "1"
        startPractice(active: true)
        XCTAssertTrue(label("Trial ends").waitForExistence(timeout: 8))
        tap("Manage subscription")
        XCTAssertTrue(label("Ends ").waitForExistence(timeout: 5))
        XCTAssertFalse(label("Trial ends").exists)
        tap("Next: add the keyboard")
        XCTAssertTrue(label("Add the keyboard.").waitForExistence(timeout: 5))
        XCTAssertTrue(label("Ends ").exists)
    }

    func testDecliningLearningDoesNotStorePractice() {
        writePracticeReply()
        XCTAssertTrue(label("igual luego").waitForExistence(timeout: 8))
        tap("See Pro plans")
        tap("first.signIn.apple")
        XCTAssertTrue(app.switches["plans.learn"].firstMatch.waitForExistence(timeout: 8))
        verifyLearningOnRelaunch("off")
    }

    func testPracticeLearningAfterVerifiedLogin() {
        writePracticeReply()
        XCTAssertTrue(label("igual luego").waitForExistence(timeout: 8))
        tap("See Pro plans")
        tap("first.signIn.apple")
        let learning = app.switches["plans.learn"].firstMatch
        XCTAssertTrue(learning.waitForExistence(timeout: 8))
        XCTAssertFalse(label("Includes the style").exists)
        learning.tap()
        XCTAssertTrue(label("Includes the style").waitForExistence(timeout: 4))
        verifyLearningOnRelaunch("authored")
    }

    func testExistingPurchaseReconcilesWithoutAnotherCheckout() {
        app.launchEnvironment["FIXTURE_OTHER_DEVICE"] = "active"
        startPractice()
        XCTAssertTrue(app.switches["plans.learn"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["subscription.offer.buy"].exists)
    }

    func testPurchaseOnAnotherDeviceWhileOfferIsOpen() {
        app.launchEnvironment["FIXTURE_OTHER_DEVICE"] = "late"
        startPractice()
        tap("subscription.offer.buy")
        XCTAssertTrue(app.switches["plans.learn"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["subscription.offer.buy"].exists)
    }

    func testExistingPurchaseKeepsOffersHiddenUntilRetry() {
        app.launchEnvironment["FIXTURE_OTHER_DEVICE"] = "retry"
        startPractice()
        let retry = app.buttons["Check purchase status"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["See Pro plans"].exists)
        XCTAssertFalse(app.buttons["subscription.offer.buy"].exists)
        retry.tap()
        XCTAssertTrue(app.switches["plans.learn"].firstMatch.waitForExistence(timeout: 8))
    }

    func testLearningIsOptionalAndPresetIsExcluded() {
        startPractice(active: true)
        let learning = app.switches["plans.learn"].firstMatch
        XCTAssertTrue(learning.waitForExistence(timeout: 8))
        XCTAssertEqual(learning.value as? String, "0")
        learning.tap()
        XCTAssertEqual(learning.value as? String, "1")
        XCTAssertFalse(label("Includes the style").exists)
        verifyLearningOnRelaunch("preset")
    }

    func testPracticeSurvivesSignInAndDecliningTheOffer() {
        startPractice()
        XCTAssertTrue(app.buttons["plan.year"].waitForExistence(timeout: 8))
        tap("subscription.offer.decline")
        XCTAssertTrue(label("quién más viene?").waitForExistence(timeout: 5))
        tap("Set up without Pro")
        XCTAssertTrue(label("Add the keyboard.").waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["subscription.offer.buy"].exists)
    }

    func testBothPlansOfferOneIntroductoryTrial() {
        app.launchEnvironment["FIXTURE_PRO_REQUIRED"] = "1"
        showOffers("both")
        XCTAssertTrue(app.buttons["plan.year"].label.contains("Save 33%"))
        let terms = app.descendants(matching: .any)["subscription.offer.terms"].firstMatch
        for (plan, price) in [("plan.month", "4,99 €"), ("plan.year", "39,99 €")] {
            tap(plan)
            XCTAssertTrue(terms.label.contains(price), terms.label)
            XCTAssertTrue(terms.label.contains("0,00 €"), terms.label)
            XCTAssertTrue(app.buttons["subscription.offer.buy"].label.contains("7-day"))
            XCTAssertTrue(app.buttons[plan].isSelected)
            // On a standard iPhone the due line plus the two renewal lines
            // need more than the 40pt frame that clipped cancellation terms.
            if app.frame.width <= 430 {
                XCTAssertGreaterThan(terms.frame.height, 48, terms.label)
            }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "QAOnly-" + plan
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    private func reloadChangedOffer() {
        app.launchEnvironment["FIXTURE_PRO_REQUIRED"] = "1"
        app.launchEnvironment["FIXTURE_TRIAL_EXPIRES"] = "1"
        showOffers("both")
        let buy = app.buttons["subscription.offer.buy"]
        tap("plan.month")
        XCTAssertTrue(buy.label.contains("7-day"))
        tap("subscription.offer.buy")
        XCTAssertTrue(app.staticTexts["subscription.offer.changed"].waitForExistence(timeout: 5))
        XCTAssertFalse(buy.exists)
        XCTAssertFalse(app.buttons["plan.month"].exists)
        tap("subscription.offer.reload")
    }

    func testOfferReloadStopsWhenAccountNowHasPro() {
        // The default fixture switches to a paid account on the second read.
        reloadChangedOffer()
        XCTAssertTrue(label("Trial ends ").waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["subscription.offer.buy"].exists)
        XCTAssertFalse(app.buttons["Try Pro"].exists)
    }

    func testTrialChangeRequiresReviewAndExplicitPayment() {
        app.launchEnvironment["FIXTURE_TRIAL_FIRST"] = "1"
        reloadChangedOffer()
        let buy = app.buttons["subscription.offer.buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 6))
        XCTAssertFalse(buy.label.contains("trial"))
        XCTAssertFalse(label("Cancelled.").exists)
        XCTAssertTrue(app.buttons["plan.month"].isSelected)
        let terms = app.descendants(matching: .any)["subscription.offer.terms"].firstMatch
        XCTAssertTrue(terms.label.contains("4,99 €"), terms.label)
        XCTAssertFalse(terms.label.contains("0,00 €"))
        tap("subscription.offer.buy")
        XCTAssertTrue(label("Cancelled.").waitForExistence(timeout: 5))
        tap("plan.year")
        XCTAssertFalse(label("Cancelled.").exists)
    }

    func testReturningCustomerSeesFullAnnualPrice() {
        showOffers("ineligible")
        verifyPlan("plan.year", price: "39,99 € every 1 year", trial: false)
        tap("Test subscription")
        XCTAssertTrue(label("Purchase cancelled.").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Try Pro"].exists)
    }

    func testUnknownEligibilityOnlyShowsMonthly() {
        showOffers("unknown")
        XCTAssertFalse(app.buttons["plan.year"].exists)
        verifyPlan("plan.month", price: "4,99 € every 1 month", trial: false)
    }

    func testAccountRechecksWithoutAnotherCheckout() {
        continueAfterFailure = false
        app.launchArguments = ["-firstRun.v2.done", "YES", "-onboardingSetupActive", "NO"]
        app.launchEnvironment["ACCOUNT_FIXTURE_HOST"] = "sandboxui-" + UUID().uuidString.lowercased() + ".invalid"
        app.launch()
        app.openAccountRow()
        let offers = app.buttons["Try Pro"]
        XCTAssertFalse(offers.exists)
        tap("Simulate sign-in")
        XCTAssertTrue(app.switches["AI help"].firstMatch.waitForExistence(timeout:5))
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
