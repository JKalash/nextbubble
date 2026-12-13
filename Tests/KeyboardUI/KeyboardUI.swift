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
    func testShareBeforeSignIn() {
        launch("shareSignedOut")
        XCTAssertTrue(app.buttons["Keep for review"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Use in keyboard"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'review offline'")).firstMatch.exists)
        tap("Hide name")
        tap("Private appointment")
        shot("ShareOffline")
        tap("Keep for review")
        tap("Review screenshot")
        XCTAssertTrue(app.buttons["Edit message, Coffee at six?"].exists)
        XCTAssertFalse(app.buttons["Edit message, Private appointment"].exists)
        XCTAssertFalse(app.staticTexts["Mira"].exists)
        XCTAssertTrue(app.staticTexts["Chat screenshot"].exists)
        XCTAssertFalse(app.buttons["Suggest reply"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'sign in to NextBubble'")).firstMatch.exists)
        shot("OfflineKeyboardReview")
        tap("Discard screenshot")
        XCTAssertTrue(app.buttons["a"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testShareLeavesPrivateLineOut() {
        launch("share")
        let privateLine = app.buttons["Them, Private appointment"]
        guard privateLine.waitForExistence(timeout: 20) else {
            shot("ShareFailure")
            XCTFail("Vision did not read the generated screenshot")
            return
        }
        shot("SharePreview")
        tap("Hide name")
        XCTAssertFalse(app.staticTexts["Mira"].exists)
        privateLine.tap()
        XCTAssertEqual(privateLine.value as? String, "Left out")
        XCTAssertTrue(app.staticTexts["Reply to “Coffee at six?”"].exists)
        XCTAssertTrue(app.buttons["Review in keyboard"].exists)
        XCTAssertFalse(app.buttons["Use in keyboard"].exists)
        shot("ShareOmission")
        tap("Review in keyboard")
        tap("Review screenshot")
        XCTAssertFalse(app.buttons["Edit message, Private appointment"].exists)
        XCTAssertTrue(app.buttons["Edit message, Coffee at six?"].exists)
        shot("ShareReview")
        tap("Suggest reply")
        let reply = app.buttons.matching(NSPredicate(format: "label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 4))
        shot("ShareReply")
        tap("See replies and guidance")
        tap("Check screenshot")
        XCTAssertTrue(app.buttons["Edit message, Coffee at six?"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Edit message, Private appointment"].exists)
        XCTAssertFalse(app.switches["Keep as Mira on this device"].exists)
        XCTAssertFalse(app.staticTexts["Mira"].exists)
        tap("Suggest reply")
        XCTAssertTrue(reply.waitForExistence(timeout:4))
        reply.tap()
        XCTAssertEqual(app.staticTexts["composer"].label, "coffee after 5?")
    }

    func testShareAutomatic() {
        launch("shareAutomatic")
        XCTAssertTrue(app.buttons["Use in keyboard"].waitForExistence(timeout: 20))
        shot("ShareAutomatic")
        tap("Use in keyboard")
        let reply = app.buttons.matching(NSPredicate(format: "label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testRecheckAutomaticScreenshot() {
        launch("shareAutomatic")
        XCTAssertTrue(app.buttons["Use in keyboard"].waitForExistence(timeout: 20))
        tap("Use in keyboard")
        let answer = app.buttons.matching(NSPredicate(format: "label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 4))
        tap("See replies and guidance")
        XCTAssertTrue(app.buttons["Check screenshot"].waitForExistence(timeout: 4))
        shot("CheckReply")
        tap("Check screenshot")
        XCTAssertTrue(app.buttons["Edit message, Coffee at six?"].waitForExistence(timeout: 4))
        tap("Swap speakers")
        XCTAssertTrue(app.staticTexts["You wrote last. They said “I finish at five”"].exists)
        shot("RecheckSpeakers")
        XCTAssertFalse(answer.exists)
        tap("Swap speakers")
        tap("Suggest reply")
        XCTAssertTrue(answer.waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testShareReviewOverride() {
        launch("share")
        XCTAssertTrue(app.buttons["Review first"].waitForExistence(timeout: 20))
        tap("Review first")
        tap("Review screenshot")
        XCTAssertTrue(app.buttons["Edit message, Private appointment"].exists)
        XCTAssertTrue(app.buttons["Suggest reply"].exists)
        tap("Discard")
        XCTAssertTrue(app.buttons["a"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
    }

    func testShareCancel() {
        launch("share")
        XCTAssertTrue(app.buttons["Them, Private appointment"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Reply to “Coffee at six?”"].exists)
        tap("Coffee at six?")
        XCTAssertTrue(app.staticTexts["You wrote last. They said “Private appointment”"].exists)
        XCTAssertFalse(app.staticTexts["Reply to “Coffee at six?”"].exists)
        tap("Private appointment")
        XCTAssertTrue(app.staticTexts["Only your messages are selected."].exists)
        XCTAssertFalse(app.staticTexts["You wrote last. They said “Private appointment”"].exists)
        tap("I finish at five")
        XCTAssertTrue(app.staticTexts["Choose at least one message."].exists)
        XCTAssertFalse(app.buttons["Review in keyboard"].isEnabled)
        tap("Cancel")
        XCTAssertTrue(app.buttons["a"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Review screenshot"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testMatchedHistoryFromTheBar() throws {
        launch("matched")
        let use = app.buttons["Use Mira’s context"]
        XCTAssertTrue(use.waitForExistence(timeout:4))
        XCTAssertTrue(app.buttons["Review screenshot"].exists)
        let h = app.buttons["h"].frame
        XCTAssertEqual(h.midY,app.frame.height - 75 - 28 - 4.0/3 - 112,accuracy:0.6)
        try checkPortraitFaces(app.screenshot())
        shot("MatchOffer")
        use.tap()
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        XCTAssertFalse(use.exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        XCTAssertEqual(app.buttons["h"].frame,h)
        shot("MatchResult")
        tap("See replies and guidance")
        tap("Messages in this reply")
        XCTAssertTrue(app.staticTexts["only the west entrance is open"].exists)
        shot("MatchContext")
    }

    func testUseHistoryOnNextCopy() {
        launch("matchedFollow")
        let use = app.buttons["Use Mira’s context"]
        XCTAssertTrue(use.waitForExistence(timeout:4))
        let h = app.buttons["h"].frame
        use.tap()
        tap("coffee after 5?")
        tap("Copy next message")
        let plain = app.buttons.matching(NSPredicate(format:"label CONTAINS 'let me check'")).firstMatch
        XCTAssertTrue(plain.waitForExistence(timeout:4))
        XCTAssertTrue(use.isHittable)
        XCTAssertTrue(app.buttons["Help me think it through"].isHittable)
        XCTAssertEqual(app.buttons["h"].frame,h)
        shot("NextCopy")
        use.tap()
        let saved = app.buttons.matching(NSPredicate(format:"label CONTAINS 'west, the others are closed'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout:4))
        XCTAssertFalse(use.exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        XCTAssertEqual(app.buttons["h"].frame,h)
        shot("NextWithHistory")
        tap("See replies and guidance")
        tap("Messages in this reply")
        XCTAssertTrue(app.staticTexts["only the west entrance is open"].exists)
        shot("NextContext")
        tap("Latest message only")
        XCTAssertTrue(plain.waitForExistence(timeout:4))
    }

    func testRecheckAfterUsingMirasContext() {
        launch("matchedRecheck")
        tap("Use Mira’s context")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        tap("See replies and guidance")
        XCTAssertTrue(app.staticTexts["Using Mira’s history and screenshot"].exists)
        shot("WithMira")
        tap("Check screenshot")
        XCTAssertTrue(app.buttons["Suggest reply"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Detach"].exists)
        XCTAssertFalse(answer.exists)
        shot("CheckMira")
        tap("Edit message, i finish work at 5")
        tap("Delete")
        tap("Numbers")
        app.buttons["7"].tap()
        tap("Done")
        XCTAssertTrue(app.buttons["Edit message, i finish work at 7"].waitForExistence(timeout:4))
        tap("Suggest reply")
        let corrected = app.buttons.matching(NSPredicate(format:"label CONTAINS 'coffee after 7?'")).firstMatch
        XCTAssertTrue(corrected.waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        tap("See replies and guidance")
        tap("Messages in this reply")
        // One copy is in the host, a second must appear in the expanded request.
        XCTAssertEqual(app.staticTexts.matching(identifier:"i finish work at 7").count,2)
        XCTAssertEqual(app.staticTexts.matching(identifier:"coffee at 3 by the station?").count,3)
        XCTAssertFalse(app.staticTexts["only the west entrance is open"].exists)
        XCTAssertFalse(app.staticTexts["Using Mira’s history and screenshot"].exists)
        shot("CorrectedMira")
    }

    func testMatchedHistoryCanBeIgnored() {
        launch("matchedReview")
        XCTAssertTrue(app.buttons["Use Mira’s context"].waitForExistence(timeout:4))
        tap("Review screenshot")
        tap("Suggest reply")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'coffee after 5?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
    }

    func testDuplicateNameRequiresReview() {
        launch("matchedDuplicate")
        XCTAssertTrue(app.buttons["Review screenshot"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Use Mira’s context"].exists)
        tap("Review screenshot")
        XCTAssertTrue(app.buttons["Suggest reply"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Use Mira’s context"].exists)
        tap("Add saved chat")
        for text in ["library", "i finish work at 5", "Suggested"] {
            let item = app.buttons.matching(NSPredicate(format:"label CONTAINS[c] %@",text)).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout:3),text)
        }
        shot("MatchDuplicate")
    }

    func testLongNameRequiresReview() {
        launch("matchedLong")
        XCTAssertTrue(app.buttons["Review screenshot"].waitForExistence(timeout:4))
        let truncated = app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Use Long name'"))
        XCTAssertEqual(truncated.count,0)
        tap("Review screenshot")
        XCTAssertTrue(app.buttons["Suggest reply"].waitForExistence(timeout:4))
    }

    func testContextReadIsSeparateFromTheTranslation() {
        launch("dateContext")
        tap("Review screenshot")
        tap("Suggest reply")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'cuéntame más'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        tap("See replies and guidance")
        let translation = app.staticTexts["I have an appointment."]
        let interpretation = app.staticTexts["They answered that they have a date."]
        XCTAssertTrue(translation.waitForExistence(timeout: 5))
        XCTAssertFalse(interpretation.exists)
        tap("Meaning in context")
        XCTAssertTrue(interpretation.waitForExistence(timeout: 4))
        XCTAssertTrue(translation.exists)
        XCTAssertTrue(app.staticTexts["alguna novedad con la persona que te gusta?"].exists)
        shot("MeaningInContext")
        tap("Meaning in context")
        XCTAssertTrue(interpretation.waitForNonExistence(timeout: 3))
        XCTAssertTrue(translation.exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testNoContextReadAcrossAnExcludedLine() {
        launch("dateContextGap")
        tap("Review screenshot")
        tap("Suggest reply")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'cuéntame más'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        tap("See replies and guidance")
        XCTAssertTrue(app.staticTexts["I have an appointment."].waitForExistence(timeout: 5))
        tap("Messages in this reply")
        XCTAssertTrue(app.staticTexts["alguna novedad con la persona que te gusta?"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["They answered that they have a date."].exists)
        XCTAssertFalse(app.staticTexts["omitted topic change"].exists)
    }

    func testScreenshot() {
        launch("screen")
        shot("Handoff")
        tap("Review screenshot")
        let target = app.staticTexts["Reply to “coffee at 3 by the station?”"]
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        shot("ReviewKeys")
        tap("Swap speakers")
        XCTAssertEqual(app.buttons.matching(identifier:"Me").count,2)
        XCTAssertTrue(app.staticTexts["You wrote last. They said “i finish work at 3”"].exists)
        XCTAssertFalse(target.exists)
        shot("Swapped")
        tap("Swap speakers")
        XCTAssertTrue(target.exists)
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
    func testRememberStaysWithTheOriginalConversation() {
        launch("rememberSwitch")
        tap("Review screenshot")
        let keep = app.switches["Keep as Mira on this device"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout:4))
        keep.coordinate(withNormalizedOffset:CGVector(dx:0.93, dy:0.5)).tap()
        tap("Keep and reply")
        tap("coffee after 5?")
        for key in ["space","h","b","b"] { app.buttons[key].tap() }
        XCTAssertTrue(app.buttons["Remember"].waitForExistence(timeout:3))
        shot("BeforeSwitch")
        tap("Next conversation")
        XCTAssertTrue(app.staticTexts["Ari"].waitForExistence(timeout:3))
        app.buttons["k"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"I can bring the book")
        XCTAssertFalse(app.buttons["Remember"].exists)
        XCTAssertFalse(app.buttons["Remember my wording"].exists)
        XCTAssertFalse(app.buttons["Undo last insertion"].exists)
        XCTAssertFalse(app.staticTexts["Mira"].exists)
        shot("AfterSwitch")
    }

    func testRememberEditedReply() {
        launch("remember")
        tap("Review screenshot")
        let keep = app.switches["Keep as Mira on this device"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout:4))
        keep.coordinate(withNormalizedOffset:CGVector(dx:0.93, dy:0.5)).tap()
        tap("Keep and reply")
        tap("coffee after 5?")
        XCTAssertFalse(app.buttons["Remember"].exists)
        for key in ["space","h","b","b"] { app.buttons[key].tap() }
        XCTAssertEqual(app.staticTexts["composer"].label,"coffee after 5? hbb")
        XCTAssertTrue(app.buttons["Remember"].waitForExistence(timeout:3))
        shot("EditedWording")
        tap("Remember")
        XCTAssertTrue(app.buttons["Undo save"].waitForExistence(timeout:3))
        shot("SavedWording")
        tap("Undo save")
        XCTAssertTrue(app.buttons["Remember"].waitForExistence(timeout:3))
        tap("Remember")
        tap("Conversation context")
        tap("Recent · Mira")
        XCTAssertTrue(app.buttons["Help me think it through"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"coffee after 5? hbb")
    }

    func testScreenshotReplyWithDraft() {
        let draft = "running a little late"
        let suggested = "coffee after 5?"
        launch("screenDraft")
        tap("Review screenshot")
        tap("Suggest reply")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", suggested)).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        shot("DraftWithReply")
        answer.tap()
        XCTAssertTrue(app.buttons["Add to end"].waitForExistence(timeout:3))
        XCTAssertEqual(app.staticTexts["composer"].label,draft)
        shot("ChoosePlacement")
        tap("Back to replies")
        XCTAssertTrue(answer.waitForExistence(timeout:3))
        answer.tap()
        tap("Add to end")
        XCTAssertEqual(app.staticTexts["composer"].label,draft + " " + suggested)
        shot("ReplyAdded")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,draft)
        shot("ReplyUndone")
        launch("screenDraft")
        tap("Review screenshot")
        tap("Suggest reply")
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        answer.tap()
        tap("Replace shown text")
        XCTAssertEqual(app.staticTexts["composer"].label,suggested)
        shot("ReplyReplaced")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,draft)
    }

    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testTranslationRetry() {
        launch("partialTranslation")
        let answer = button(containing:"A qué hora?")
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        let retry = app.buttons["Retry translation"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        XCTAssertFalse(button(containing:"They’re asking about tomorrow.").exists)
        shot("TranslationFailed")
        retry.tap()
        XCTAssertTrue(button(containing:"Are you free tomorrow?").waitForExistence(timeout: 4))
        XCTAssertFalse(retry.exists)
        XCTAssertTrue(answer.exists)
        shot("TranslationRecovered")
        answer.tap()
        XCTAssertEqual(app.staticTexts["composer"].label, "A qué hora?")
    }

    func testSelectionStreamRetry() {
        launch("partialStream")
        XCTAssertTrue(button(containing:"A qué hora?").waitForExistence(timeout: 5))
        tap("See replies and guidance")
        let retry = app.buttons["Retry translation"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["unfinished words"].exists)
        XCTAssertFalse(app.buttons["Replace selection with translation"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "¿Estás libre mañana?")
        shot("StreamInterrupted")
        retry.tap()
        XCTAssertTrue(app.buttons["Replace selection with translation"].waitForExistence(timeout: 4))
        tap("Replace selection with translation")
        XCTAssertEqual(app.staticTexts["composer"].label, "Are you free tomorrow?")
    }

    func testReplyRetry() {
        launch("partialReply")
        let meaning = button(containing:"Are you free tomorrow?")
        XCTAssertTrue(meaning.waitForExistence(timeout: 5))
        let retry = app.buttons["Retry replies"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        shot("RepliesFailed")
        retry.tap()
        XCTAssertTrue(button(containing:"A qué hora?").waitForExistence(timeout: 4))
        XCTAssertTrue(meaning.exists)
        XCTAssertFalse(retry.exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testPendingUsesKeepBothRetryButtonsIndependent() {
        launch("partialPending")
        let replies = app.buttons["Retry replies"]
        let meaning = app.buttons["Retry translation"]
        XCTAssertTrue(replies.waitForExistence(timeout: 5))
        XCTAssertTrue(meaning.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'in progress'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Daily limit'")).firstMatch.exists)
        shot("PendingBoth")
        meaning.tap()
        let translated = button(containing:"Are you free tomorrow?")
        XCTAssertTrue(translated.waitForExistence(timeout: 4))
        XCTAssertFalse(meaning.exists)
        XCTAssertTrue(replies.exists)
        replies.tap()
        XCTAssertTrue(button(containing:"A qué hora?").waitForExistence(timeout: 4))
        XCTAssertTrue(translated.exists)
        XCTAssertFalse(replies.exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testExhaustedTranslations() {
        launch("partialLimit")
        XCTAssertTrue(button(containing:"A qué hora?").waitForExistence(timeout: 5))
        let compact = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Translation limit · Resets at'")).firstMatch
        XCTAssertTrue(compact.waitForExistence(timeout: 4))
        shot("IncomingTranslationCap")
        tap("See replies and guidance")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Daily limit for language previews. Resets at'")).firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Retry translation"].exists)
        tap("Back to keyboard")
        button(containing:"A qué hora?").tap()
        XCTAssertEqual(app.staticTexts["composer"].label, "A qué hora?")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
    }

    func testExhaustedReplies() {
        launch("partialReplyLimit")
        XCTAssertTrue(button(containing:"Are you free tomorrow?").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Daily limit for reply requests. Resets at'")).firstMatch.waitForExistence(timeout: 3))
        shot("IncomingReplyCap")
        XCTAssertFalse(app.buttons["Retry replies"].exists)
        XCTAssertFalse(app.buttons["Try again"].exists)
    }

    func testRetryMeaningBesideDraft() {
        launch("partialDraft")
        let original = "Can we meet tomorrow?"
        XCTAssertTrue(button(containing:"¿Estás libre mañana?").waitForExistence(timeout: 5))
        tap("Conversation context")
        let retry = app.buttons["Retry translation"]
        XCTAssertTrue(retry.waitForExistence(timeout: 3))
        retry.tap()
        XCTAssertTrue(app.staticTexts["Are you free tomorrow?"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["composer"].label, original)
        tap("Back to keyboard")
        XCTAssertTrue(button(containing:"Are you free tomorrow?").waitForExistence(timeout: 3))
    }

    func testFailedUpdatePreservesEarlierChoices() {
        launch("failedUpdate")
        let answer = button(containing:"coffee after 3?")
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        tap("See replies and guidance")
        tap("Tell it what you want to say")
        for letter in "later" { app.buttons[String(letter)].tap() }
        tap("Update")
        let previous = app.buttons["Show previous replies"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5))
        XCTAssertFalse(answer.exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
        shot("UpdateFailed")
        previous.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 3))
        XCTAssertTrue(button(containing:"Tell it what you want to say").exists)
        XCTAssertFalse(previous.exists)
        XCTAssertEqual(app.staticTexts["composer"].label, "Message")
        shot("UpdateRestored")
        answer.tap()
        XCTAssertEqual(app.staticTexts["composer"].label, "coffee after 3?")
    }

    func testClippedReplyReview() {
        launch("longReply")
        let composer = app.staticTexts["composer"]
        let next = app.buttons["Next suggestion"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
        let maybe = button(containing: "Según cómo")
        XCTAssertTrue(maybe.waitForExistence(timeout: 3))
        shot("MeaningStrip")
        maybe.tap()
        XCTAssertEqual(composer.label, "Message")
        let meaning = "It depends on how the day goes. I can’t give you a definite answer yet, so please don’t take this as a promise that I can make it tomorrow."
        XCTAssertTrue(app.buttons["Use reply"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", meaning)).firstMatch.exists)
        XCTAssertFalse(button(containing: "A qué hora?").exists)
        shot("ReviewMeaning")
        tap("Back to keyboard")
        XCTAssertEqual(next.value as? String, "2 of 3")
        next.tap()
        XCTAssertTrue(button(containing: "Mañana no puedo").waitForExistence(timeout: 3))
        XCTAssertEqual(next.value as? String, "3 of 3")
        shot("LongReplyStrip")
        let reply = "Mañana no puedo, pero si quieres lo dejamos para otro día y te escribo cuando sepa cómo tengo la semana."
        tap("Mañana no puedo")
        XCTAssertTrue(app.staticTexts[reply].waitForExistence(timeout: 3))
        XCTAssertEqual(composer.label, "Message")
        XCTAssertTrue(app.staticTexts["Are you free tomorrow?"].exists)
        shot("ReviewLongReply")
        tap("All replies")
        XCTAssertTrue(button(containing: "A qué hora?").waitForExistence(timeout: 3))
        tap("Back to keyboard")
        XCTAssertEqual(next.value as? String, "3 of 3")
        tap("Mañana no puedo")
        tap("Use reply")
        XCTAssertEqual(composer.label, reply)
        tap("Undo last insertion")
        XCTAssertEqual(composer.label, "Message")
    }

    func testCopyBeforePollingDiscardsTheReviewedAnswer() {
        launch("longReplyNewCopy")
        tap("Next suggestion")
        tap("Según cómo")
        XCTAssertTrue(app.buttons["Use reply"].waitForExistence(timeout:3))
        shot("BeforeNewCopy")
        tap("Copy next message")
        tap("Use reply")
        let composer = app.staticTexts["composer"]
        XCTAssertEqual(composer.label,"Message")
        XCTAssertFalse(app.buttons["Use reply"].exists)
        XCTAssertTrue(app.staticTexts["New copy. Previous suggestions cleared."].waitForExistence(timeout:3))
        shot("EarlierAnswerCleared")
        tap("Check clipboard")
        XCTAssertTrue(button(containing:"Respect their request").waitForExistence(timeout:3))
        XCTAssertFalse(app.buttons["Next suggestion"].exists)
        XCTAssertEqual(composer.label,"Message")
        shot("BoundaryAfterCopy")
        tap("Dismiss")
        app.buttons["h"].tap()
        XCTAssertEqual(composer.label,"h")
    }

    func testHostEditDismissesReviewAndRestoresTyping() {
        launch("longReplyChange")
        let composer = app.staticTexts["composer"]
        tap("Next suggestion")
        tap("Según cómo")
        XCTAssertTrue(app.buttons["Use reply"].waitForExistence(timeout: 3))
        tap("Load host draft")
        XCTAssertEqual(composer.label, "Different conversation")
        XCTAssertTrue(app.buttons["h"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Use reply"].exists)
        tap("Clear host draft")
        XCTAssertEqual(composer.label, "Message")
        XCTAssertFalse(app.buttons["Next suggestion"].exists)
        XCTAssertFalse(button(containing: "Según cómo").exists)
        app.buttons["h"].tap()
        XCTAssertEqual(composer.label, "h")
    }

    func testRejectedReplacementRestoresDraft() {
        launch("longReplyRejected")
        let composer = app.staticTexts["composer"]
        let draft = "running a little late"
        XCTAssertTrue(app.buttons["Next suggestion"].waitForExistence(timeout: 5))
        tap("Next suggestion")
        tap("Según cómo")
        XCTAssertEqual(composer.label, draft)
        tap("Use reply")
        tap("Replace shown text")
        XCTAssertTrue(app.buttons["Restore draft"].waitForExistence(timeout: 3))
        XCTAssertEqual(composer.label, "Message")
        XCTAssertTrue(app.staticTexts["Check your draft"].exists)
        XCTAssertFalse(app.buttons["Undo last insertion"].exists)
        shot("RestoreDraft")
        tap("Restore draft")
        XCTAssertEqual(composer.label, draft)
        XCTAssertFalse(app.buttons["Restore draft"].exists)
        XCTAssertFalse(app.buttons["Undo last insertion"].exists)
        shot("RecoveredDraft")
    }

    func testReviewedReplyWithDraft() {
        launch("longReplyDraft")
        let composer = app.staticTexts["composer"]
        let draft = "running a little late"
        XCTAssertTrue(app.buttons["Next suggestion"].waitForExistence(timeout: 5))
        tap("Next suggestion")
        tap("Según cómo")
        XCTAssertEqual(composer.label, draft)
        shot("ReviewWithDraft")
        tap("Use reply")
        shot("ReviewPlacement")
        tap("Back to replies")
        XCTAssertEqual(composer.label, draft)
        tap("Use reply")
        tap("Add to end")
        XCTAssertEqual(composer.label, draft + " Según cómo vaya el día")
        tap("Undo last insertion")
        XCTAssertEqual(composer.label, draft)
    }

    func testReviewedReplyWithSelection() {
        launch("longReplySelection")
        let composer = app.staticTexts["composer"]
        let original = "¿Estás libre mañana?"
        XCTAssertTrue(app.buttons["Next suggestion"].waitForExistence(timeout: 5))
        tap("Next suggestion")
        tap("Según cómo")
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout: 3))
        XCTAssertEqual(composer.label, original)
        shot("ReviewSelection")
        tap("Back to keyboard")
        XCTAssertEqual(composer.label, original)
        tap("Según cómo")
        tap("Replace selection")
        XCTAssertEqual(composer.label, "Según cómo vaya el día")
        shot("ReviewReplaced")
        tap("Undo last insertion")
        XCTAssertEqual(composer.label, original)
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
    func testMissingQuestionBetweenVisibleMessages() {
        launch("shortScreenGap")
        tap("Review screenshot")
        XCTAssertTrue(app.buttons["Edit message, cancel the trip?"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Edit message, excluded"].exists)
        XCTAssertFalse(app.buttons["Suggest reply"].exists)
        tap("Add my question")
        XCTAssertTrue(app.staticTexts["What did you ask?"].waitForExistence(timeout:4))
        for key in ["t","e","a"] { app.buttons[key].tap() }
        tap("Suggest")
        // The simulated service accepts only the new question and answer.
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'what kind of tea?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
    }

    func testIsolatedScreenAnswer() {
        launch("shortScreen")
        tap("Review screenshot")
        XCTAssertTrue(app.staticTexts["What were they answering when they said “yeah”?"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Suggest reply"].exists)
        XCTAssertFalse(app.buttons["Edit message, excluded"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH '1 message ·'")).firstMatch.exists)
        shot("AnswerScreen")
        tap("Edit message, yeah")
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        tap("Add my question")
        XCTAssertTrue(app.staticTexts["What did you ask?"].waitForExistence(timeout: 4))
        for key in ["t","e","a"] { app.buttons[key].tap() }
        shot("AnswerQuestion")
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        tap("Suggest")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'what kind of tea?'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        shot("AnswerReply")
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
        XCTAssertTrue(app.staticTexts["yeah 😅"].exists)
        shot("QuestionContext")
    }
    func testDraftRetryKeepsOriginalAndReview() {
        launch("retryPreview")
        tap("Translate draft")
        XCTAssertTrue(app.buttons["Retry translation"].waitForExistence(timeout:4))
        let composer = app.staticTexts["composer"]
        XCTAssertEqual(composer.label,"Can we meet tomorrow?")
        shot("DraftVerificationRetry")
        tap("Retry translation")
        tap("Review draft")
        XCTAssertTrue(app.staticTexts["Quedamos mañana?"].exists)
        XCTAssertEqual(composer.label,"Can we meet tomorrow?")
        tap("Replace text")
        XCTAssertEqual(composer.label,"Quedamos mañana?")
        tap("Undo last insertion")
        XCTAssertEqual(composer.label,"Can we meet tomorrow?")
    }

    func testPolishRetryClearsPartialAndKeepsMode() {
        launch("retryPreviewPolish")
        tap("Polish draft")
        XCTAssertTrue(app.buttons["Retry polish"].waitForExistence(timeout:4))
        XCTAssertFalse(app.staticTexts["unfinished words"].exists)
        XCTAssertTrue(app.staticTexts["Polish stopped early. Your text is unchanged."].exists)
        shot("DraftPolishRetry")
        tap("Retry polish")
        tap("Review draft")
        XCTAssertTrue(app.staticTexts["Polished"].exists)
        XCTAssertTrue(app.staticTexts["can we meet?"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"um can we can we meet?")
    }

    func testSelectedDraftRetryRequiresSeparateReplacement() {
        launch("retryPreviewSelection")
        tap("Translate selection to Spanish")
        tap("Retry translation")
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        tap("Replace selection")
        XCTAssertEqual(app.staticTexts["composer"].label,"Quedamos mañana?")
    }

    func testAutomaticDraftRetryPreservesIncomingTranslation() {
        launch("retryPreviewAutomatic")
        XCTAssertTrue(app.buttons["Are you free tomorrow?"].waitForExistence(timeout:5))
        tap("Delete")
        tap("Retry translation")
        XCTAssertTrue(app.buttons["Replace draft with translation"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow")
        tap("Cancel preview")
        XCTAssertTrue(app.buttons["Are you free tomorrow?"].waitForExistence(timeout:4))
    }

    func testDraftDailyCapDoesNotOfferRetry() {
        launch("retryPreviewLimit")
        tap("Translate draft")
        let notice = app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'Daily limit'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout:4))
        XCTAssertTrue(notice.label.contains("language previews. Resets at"))
        XCTAssertFalse(app.buttons["Retry translation"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        shot("DraftDailyCap")
        tap("Cancel preview")
        XCTAssertTrue(app.buttons["Polish draft"].exists)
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
        XCTAssertTrue(app.staticTexts["Quedamos mañana?"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        shot("DraftTranslated")
        tap("Back")
        tap("Cancel preview")
        XCTAssertTrue(app.buttons["Polish draft"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
    }
    func testCopyDuringDraftKeepsKeysInPlace() throws {
        launch("draftIncoming")
        let translate = app.buttons["Translate my draft"]
        XCTAssertTrue(translate.waitForExistence(timeout:5))
        XCTAssertTrue(app.buttons["Are you free tomorrow?"].waitForExistence(timeout:4))
        XCTAssertFalse(app.buttons["Suggest reply"].exists)
        let h = app.buttons["h"]
        let original = h.frame
        shot("DraftIncoming")
        try checkPortraitFaces(app.screenshot())
        translate.tap()
        tap("Review draft")
        XCTAssertTrue(app.staticTexts["Quedamos mañana?"].exists)
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        tap("Back")
        tap("Cancel preview")
        XCTAssertTrue(translate.waitForExistence(timeout:3))
        XCTAssertEqual(h.frame, original)
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Replace draft with translation"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow")
        XCTAssertEqual(h.frame, original)
        shot("DraftAutomatic")
        try checkPortraitFaces(app.screenshot())
        tap("Cancel preview")
        XCTAssertTrue(translate.waitForExistence(timeout:3))
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow")
        XCTAssertEqual(h.frame, original)
    }

    func testHighlightedDraft() {
        launch("highlight")
        shot("SelectionTools")
        tap("Translate selection to Spanish")
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        shot("SelectionPreview")
        tap("Replace selection")
        XCTAssertEqual(app.staticTexts["composer"].label,"Quedamos mañana?")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,"Can we meet tomorrow?")
        launch("dictated")
        tap("Polish selection")
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout:4))
        shot("Polished")
        tap("Replace selection")
        XCTAssertEqual(app.staticTexts["composer"].label,"can we meet?")
    }
    func testMixedSelectionReviewAndReply() {
        launch("arabizi")
        let original = "ma ra7 2e2dar abel l 8, dont wait 3layye"
        let review = app.buttons["Review selection"]
        XCTAssertTrue(review.waitForExistence(timeout:4))
        let composerY = app.staticTexts["composer"].frame.maxY
        shot("MixedSelected")
        review.tap()
        XCTAssertTrue(app.buttons["Translate only"].waitForExistence(timeout:3))
        XCTAssertEqual(app.staticTexts["composer"].frame.maxY,composerY,accuracy:1)
        shot("MixedReview")
        app.buttons["Cancel"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,original)
        tap("Review selection")
        app.buttons["Translate + reply"].tap()
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'ok khalas mnebda'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:5))
        XCTAssertEqual(app.staticTexts["composer"].label,original)
        shot("MixedReplies")
        tap("See replies and guidance")
        XCTAssertTrue(app.staticTexts["I can’t make it before 8, don’t wait for me"].waitForExistence(timeout:4))
        shot("MixedMeaning")
        tap("Replace selection with translation")
        XCTAssertEqual(app.staticTexts["composer"].label,"I can’t make it before 8, don’t wait for me")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,original)
    }

    func testMixedReplyEnglishVersion() {
        launch("arabizi")
        let original = app.staticTexts["composer"].label
        tap("Review selection")
        tap("Translate + reply")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'ok khalas mnebda'")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout:5))
        tap("See replies and guidance")
        let versions = app.buttons.matching(NSPredicate(format:"label == 'Insert the English version'"))
        let english = versions.firstMatch
        XCTAssertTrue(english.waitForExistence(timeout:4))
        english.tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"OK, we’ll start.")
        tap("Undo last insertion")
        XCTAssertEqual(app.staticTexts["composer"].label,original)
    }

    func testMixedSelectionTranslationOnly() {
        launch("arabiziOnly")
        tap("Review selection")
        app.buttons["Translate only"].tap()
        let result = "Pas avant 8 h, commencez sans moi"
        if !app.buttons["Replace selection"].waitForExistence(timeout:3) {
            tap("Review draft")
        }
        XCTAssertTrue(app.buttons["Replace selection"].waitForExistence(timeout:4))
        XCTAssertEqual(app.staticTexts["composer"].label,"ma ra7 2e2dar abel l 8, commencez sans moi")
        shot("MixedFrench")
        tap("Replace selection")
        XCTAssertEqual(app.staticTexts["composer"].label,result)
    }

    func testForeignSelection() {
        launch("foreign")
        let answer = app.buttons.matching(NSPredicate(format:"label CONTAINS 'A qué hora?'")).firstMatch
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
    func testDeletingAnExtraLetterKeepsSpellingAndUndo() {
        launch("restricted")
        XCTAssertTrue(app.buttons["t"].waitForExistence(timeout:4))
        for key in ["t","e","h","x","Delete"] { app.buttons[key].tap() }
        XCTAssertEqual(app.staticTexts["composer"].label,"teh")
        XCTAssertTrue(app.buttons["Use the"].waitForExistence(timeout:4))
        tap("space")
        XCTAssertEqual(app.staticTexts["composer"].label,"the ")
        tap("Delete")
        XCTAssertEqual(app.staticTexts["composer"].label,"teh")
        tap("space")
        XCTAssertEqual(app.staticTexts["composer"].label,"teh ")
    }

    func testSpellingWhileTypingOffline() {
        launch("restricted")
        for letter in ["t","e","h"] { app.buttons[letter].tap() }
        XCTAssertTrue(app.buttons["Use the"].waitForExistence(timeout:4))
        shot("LocalWords")
        app.buttons["space"].tap()
        XCTAssertTrue(app.staticTexts["composer"].label == "the ")
        app.buttons["Delete"].tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"teh")
        shot("SpellingUndo")
        app.buttons["space"].tap()
        for letter in ["t","e","h"] { app.buttons[letter].tap() }
        tap("Use the")
        XCTAssertEqual(app.staticTexts["composer"].label,"teh the ")
        shot("WordUsed")
    }

    func testPortraitKeyboardGeometry() throws {
        launch("grid")
        let h = app.buttons["h"]
        XCTAssertTrue(h.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["return"].exists)
        shot("Grid")
        try checkPortraitFaces(app.screenshot())
        let size = app.frame.size
        // The layout host reserves the system's 75 pt below the keys.
        let column = (size.width - 20.0 / 3) / 10
        let baseline = size.height - 75 - 28 - 4.0 / 3
        for (index, row) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            for (position, letter) in row.enumerated() {
                let key = app.buttons[String(letter)].frame
                // The outside keys also own the passive margins.
                if index == 0 || (position > 0 && position < row.count - 1) {
                    let distance = CGFloat(position) - CGFloat(row.count - 1) / 2
                    XCTAssertEqual(key.midX, size.width / 2 + distance * column, accuracy: 0.6, String(letter))
                }
                XCTAssertEqual(key.midY, baseline - CGFloat(3 - index) * 56, accuracy: 0.6, String(letter))
            }
        }
        h.press(forDuration: 1.5)
        XCTAssertEqual(app.staticTexts["composer"].label, "h")
    }

    func testTouchesBetweenPortraitKeyFaces() {
        launch("grid")
        XCTAssertTrue(app.buttons["h"].waitForExistence(timeout:5))
        // Tap on either side of the midpoint in each gap, in screen coordinates.
        // Derive positions from the reference grid, independent of accessibility frames.
        let size = app.frame.size
        let pitch = (size.width - 20.0 / 3) / 10
        let x = size.width / 2 + pitch
        let y = size.height - 75 - 28 - 4.0 / 3 - 112
        let root = app.coordinate(withNormalizedOffset: .zero)
        var typed = ""
        func hit(_ dx: CGFloat, _ dy: CGFloat, _ key: String) {
            root.withOffset(CGVector(dx:x + dx, dy:y + dy)).tap()
            typed += key
            XCTAssertEqual(app.staticTexts["composer"].label, typed, "Tap near \(key)")
        }
        hit(pitch / 2 - 2, 0, "h")
        hit(pitch / 2 + 2, 0, "j")
        hit(8, -31, "u")
        hit(8, -25, "h")
        hit(0, 25, "h")
        hit(0, 31, "b")
        hit(0, 81, "b")
        hit(0, 87, " ")
    }

    func testDeleteAndEmojiKeys() {
        launch("grid")
        let composer = app.staticTexts["composer"]
        let delete = app.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        for letter in ["h", "e", "y"] { app.buttons[letter].tap() }
        delete.tap()
        XCTAssertEqual(composer.label, "he")
        delete.press(forDuration: 0.9)
        XCTAssertEqual(composer.label, "Message")
        app.buttons["Emoji"].tap()
        let face = app.buttons["emoji-Faces-0"]
        XCTAssertTrue(face.waitForExistence(timeout: 4))
        face.tap()
        app.buttons["Letters"].tap()
        app.buttons["j"].tap()
        XCTAssertEqual(composer.label, "😂j")
        delete.tap()
        XCTAssertEqual(composer.label, "😂")
        delete.tap()
        XCTAssertEqual(composer.label, "Message")
    }

    func testSearchKey() throws {
        launch("search")
        let search = app.buttons["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        shot("SearchGrid")
        try checkPortraitFaces(app.screenshot())
        XCTAssertFalse(search.isEnabled)
        app.buttons["h"].tap()
        XCTAssertTrue(search.isEnabled)
        app.buttons["Delete"].tap()
        XCTAssertFalse(search.isEnabled)
        app.buttons["a"].tap()
        search.tap()
        XCTAssertEqual(app.staticTexts["composer"].label, "a\n")
    }

    func testSpaceSettingsDoNotInsertSpace() {
        launch("grid")
        XCTAssertTrue(app.buttons["space"].waitForExistence(timeout:4))
        app.buttons["space"].press(forDuration:0.9)
        XCTAssertTrue(app.descendants(matching:.any)["Correct common typos"].firstMatch.waitForExistence(timeout:3))
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
    }

    func testCancelLetterAndTypeAfterShift() {
        launch("grid")
        XCTAssertTrue(app.buttons["e"].waitForExistence(timeout:4))
        let start = app.buttons["e"].coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        start.press(forDuration:0.08,thenDragTo:start.withOffset(CGVector(dx:0,dy:125)))
        XCTAssertEqual(app.staticTexts["composer"].label,"Message")
        for key in ["Shift","A","b","space","c"] { app.buttons[key].tap() }
        XCTAssertEqual(app.staticTexts["composer"].label,"Ab c")
    }

    func testPlainHoldAndDeliberateAccents() {
        launch("grid")
        XCTAssertTrue(app.buttons["e"].waitForExistence(timeout:4))
        app.buttons["e"].press(forDuration:0.72)
        app.buttons["n"].press(forDuration:0.72)
        XCTAssertEqual(app.staticTexts["composer"].label,"en")
        for (start,end) in [("e","r"),("n","b")] {
            let from = app.buttons[start].coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
            let to = app.buttons[end].coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
            from.press(forDuration:0.72,thenDragTo:to)
        }
        XCTAssertEqual(app.staticTexts["composer"].label,"enéñ")
    }

    func testOuterLetterTargets() {
        launch("restricted")
        XCTAssertTrue(app.buttons["a"].waitForExistence(timeout:4))
        let left = app.buttons["a"].frame.midY
        let root = app.coordinate(withNormalizedOffset: .zero)
        root.withOffset(CGVector(dx:9,dy:left)).tap()
        root.withOffset(CGVector(dx:app.frame.width-9,dy:left)).tap()
        XCTAssertEqual(app.staticTexts["composer"].label,"al")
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
