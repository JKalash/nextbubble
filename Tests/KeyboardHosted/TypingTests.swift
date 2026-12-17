import Combine
import UIKit
import XCTest
@testable import KeyboardHost

@MainActor private final class TypingField: NSObject, UITextDocumentProxy {
    private let input = UITextField()
    var text: String { input.text ?? "" }
    var documentIdentifier = UUID()
    var beforeReads = 0
    var window: Int?
    var documentContextBeforeInput: String? {
        beforeReads += 1
        if let window { return String(text.suffix(window)) }
        return text
    }
    var documentContextAfterInput: String? { "" }
    var documentInputMode: UITextInputMode? { nil }
    var selectedText: String?
    var hasText: Bool { !text.isEmpty }
    var keyboardType: UIKeyboardType = .default
    var autocorrectionType: UITextAutocorrectionType = .default
    var isSecureTextEntry = false
    func insertText(_ value: String) { input.insertText(value) }
    func deleteBackward() { input.deleteBackward() }
    func adjustTextPosition(byCharacterOffset offset: Int) { XCTFail("Unexpected cursor move") }
    func setMarkedText(_ markedText: String, selectedRange: NSRange) { XCTFail("Unexpected marked text") }
    func unmarkText() { XCTFail("Unexpected unmark") }
}

@MainActor private final class TypingHost: UIInputViewController {
    let field = TypingField()
    override var textDocumentProxy: UITextDocumentProxy { field }
    var access = false
    override var hasFullAccess: Bool { access }
    override var needsInputModeSwitchKey: Bool { false }
}

final class TypingTests: XCTestCase {
    private func restorePreference(_ prior: Any?) {
        let key = TypingCorrection.preferenceKey
        if let prior { UserDefaults.standard.set(prior, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }

    @MainActor private func settle(_ state: KeyboardState) async throws {
        for _ in 0..<100 where state.editing { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(state.editing)
    }

    func testReactionsDoNotProvideTheMissingQuestion() {
        for message in ["yeah 😅","YEP😂!", "¡Sí! 🙌🏾", "😬 ok... 👍🏻", "D’accord ❤️", "va bene\n🙂"] {
            XCTAssertTrue(LanguageDetector.needsEarlierMessage(message),message)
            XCTAssertNil(LanguageDetector.confidentLanguage(in:message),message)
            let shot = ChatCapture(title:"Sam",lines:[.init(speaker:.them,text:message)],clearSharedScreen:true)
            XCTAssertTrue(shot.needsQuestion,message)
            XCTAssertFalse(shot.canSuggestAutomatically,message)
            XCTAssertEqual(shot.thread.turns.last?.text,message)
            let full = ChatCapture(title:"Sam", lines:[
                .init(speaker:.me,text:"should I invite jake?"), .init(speaker:.them,text:message)
            ],clearSharedScreen:true)
            XCTAssertFalse(full.needsQuestion,message)
            // A standalone emoji row still requires screenshot review.
            XCTAssertEqual(full.canSuggestAutomatically, !message.contains("\n"),message)
        }
        for message in ["yeah 😅 at six", "yeah 3️⃣", "yeah 🕗", "yeah 📍", "yeah 🙅", "yeah 👎",
                        "sí ❤️ pero mañana", "ok ماشي", "ok 7abibi", "ye😅ah", "😅", "no 😅",
                        "“yeah” 😅", "@yeah", "yeah 😅\nplease stop messaging me"] {
            XCTAssertFalse(LanguageDetector.needsEarlierMessage(message),message)
        }
    }

    @MainActor func testPlainTypingLeavesIdleTranslationAlone() {
        let host = TypingHost()
        host.access = true
        let state = KeyboardState()
        state.owner = host
        state.preferences.automaticReplies = true
        let key = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(prior); state.disappear() }
        state.sync()
        var translationChanges = 0
        var toolbarChanges = 0
        let translations = state.outgoing.objectWillChange.sink { translationChanges += 1 }
        let toolbar = state.objectWillChange.sink { toolbarChanges += 1 }
        defer { toolbar.cancel(); translations.cancel() }
        let message = String(repeating:"hello how are you today ",count:5)
        host.field.beforeReads = 0
        let start = ContinuousClock.now
        for key in message { state.type(String(key)) }
        let duration = start.duration(to:.now)
        let reads = host.field.beforeReads
        print("Typing sample \(message.count) keys, \(reads) before reads, \(translationChanges) translation and \(toolbarChanges) toolbar notifications in \(duration)")
        XCTAssertEqual(host.field.text,message)
        XCTAssertLessThanOrEqual(reads,2 * message.count)
        XCTAssertEqual(translationChanges,0)
        XCTAssertLessThanOrEqual(toolbarChanges,message.count + 2)
        XCTAssertFalse(state.outgoing.isBusy)
    }

    @MainActor func testCorrectionsAndUndoWhenTheHostMovesItsTextWindow() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        let key = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(prior); state.disappear() }
        host.field.window = 48
        var expected = String(repeating:"the plan for tomorrow is ",count:5)
        host.field.insertText(expected)
        state.sync()
        for (word, fixed) in [("teh","the"),("graicas","gracias"),("messagge","message"),("tomorow","tomorrow")] {
            for letter in word + " " { state.type(String(letter)) }
            try await settle(state)
            XCTAssertEqual(host.field.text,expected + fixed + " ")
            state.deleteCharacter()
            try await settle(state)
            XCTAssertEqual(host.field.text,expected + word)
            state.type(" ")
            expected += word + " "
            XCTAssertEqual(host.field.text,expected)
        }
    }

    @MainActor func testHostChangesPermanentlyInvalidateSpellingAndCorrectionUndo() async throws {
        let key = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(prior) }
        for interruption in ["different document","protected","selection","same field, different text"] {
            for corrected in [false,true] {
                let host = TypingHost()
                let state = KeyboardState()
                state.owner = host
                defer { state.disappear() }
                let document = host.field.documentIdentifier
                for letter in corrected ? "teh " : "teh" { state.type(String(letter)) }
                try await settle(state)
                XCTAssertEqual(host.field.text,corrected ? "the " : "teh")
                switch interruption {
                case "different document": host.field.documentIdentifier = UUID()
                case "protected": host.field.isSecureTextEntry = true
                case "selection": host.field.selectedText = "selected"
                default: host.field.insertText("x")
                }
                state.sync()
                host.field.documentIdentifier = document
                host.field.isSecureTextEntry = false
                host.field.selectedText = nil
                if interruption == "same field, different text" { host.field.deleteBackward() }
                state.sync()
                if corrected { state.deleteCharacter() } else { state.type(" ") }
                try await settle(state)
                XCTAssertEqual(host.field.text,corrected ? "the" : "teh ",interruption)
            }
        }
    }

    @MainActor func testRapidKeysDuringCorrectionsStayInOrder() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        let key = TypingCorrection.preferenceKey
        let previous = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(previous); state.disappear() }
        // No scheduling gaps between either thumb or between words.
        for key in "teh graicas " { state.type(String(key)) }
        state.deleteCharacter()
        for key in " ma3 mum ❤️" { state.type(String(key)) }
        try await settle(state)
        XCTAssertEqual(host.field.text,"the graicas ma3 mum ❤️")
    }

    @MainActor func testBufferedKeysCannotCrossFieldsOrSurviveDismissal() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        let key = TypingCorrection.preferenceKey
        let previous = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(previous); state.disappear() }
        for key in "teh private" { state.type(String(key)) }
        host.field.documentIdentifier = UUID()
        try await settle(state)
        XCTAssertEqual(host.field.text,"teh")
        for key in " teh private" { state.type(String(key)) }
        state.disappear()
        try await settle(state)
        state.appear()
        state.type("!")
        XCTAssertEqual(host.field.text,"teh teh!")
    }

    @MainActor func testLocalWordChoicesAndUndoWithoutFullAccess() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        let key = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(prior); state.disappear() }
        for letter in "teh" { state.type(String(letter)) }
        for _ in 0..<120 where state.wordChoices?.alternatives.isEmpty != false { try await Task.sleep(for:.milliseconds(20)) }
        let options = try XCTUnwrap(state.wordChoices)
        XCTAssertEqual(options.typed,"teh")
        XCTAssertEqual(options.alternatives.first,"the")
        XCTAssertEqual(host.field.text,"teh")
        state.chooseWord("the", from:options)
        try await settle(state)
        XCTAssertEqual(host.field.text,"the ")
        state.deleteCharacter()
        try await settle(state)
        XCTAssertEqual(host.field.text,"teh")
        state.type(" ")
        XCTAssertEqual(host.field.text,"teh ")
        for letter in "teh" { state.type(String(letter)) }
        for _ in 0..<120 where state.wordChoices?.alternatives.isEmpty != false { try await Task.sleep(for:.milliseconds(20)) }
        let fresh = try XCTUnwrap(state.wordChoices)
        state.chooseWord(fresh.typed, from:fresh)
        try await settle(state)
        XCTAssertEqual(host.field.text,"teh teh ")
    }

    @MainActor func testSpellingDoesNotRewriteMovedOrProtectedText() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        let key = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey:key)
        UserDefaults.standard.set(true,forKey:key)
        defer { restorePreference(prior); state.disappear() }
        for letter in "teh" { state.type(String(letter)) }
        for _ in 0..<120 where state.wordChoices?.alternatives.isEmpty != false { try await Task.sleep(for:.milliseconds(20)) }
        let choices = try XCTUnwrap(state.wordChoices)
        host.field.documentIdentifier = UUID()
        state.chooseWord("the", from:choices)
        XCTAssertFalse(state.editing)
        XCTAssertNil(state.wordChoices)
        host.field.isSecureTextEntry = true
        for letter in " teh" { state.type(String(letter)) }
        try await Task.sleep(for:.milliseconds(180))
        XCTAssertNil(state.wordChoices)
        host.field.isSecureTextEntry = false
        for letter in " 7abibi" { state.type(String(letter)) }
        try await Task.sleep(for:.milliseconds(180))
        XCTAssertNil(state.wordChoices)
        UserDefaults.standard.set(false,forKey:key)
        for letter in " teh" { state.type(String(letter)) }
        try await Task.sleep(for:.milliseconds(180))
        XCTAssertNil(state.wordChoices)
        XCTAssertEqual(host.field.text,"teh teh 7abibi teh")
    }

    @MainActor func testSpaceCorrectsOfflineAndBackspaceAcceptsOriginal() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        // Another run may have left the fixture's choice off when the
        // simulator shut down. Exercise this case with corrections enabled.
        let preference = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey: preference)
        UserDefaults.standard.set(true, forKey: preference)
        defer { restorePreference(prior); state.disappear() }
        for key in "teh " { state.type(String(key)) }
        try await settle(state)
        XCTAssertEqual(host.field.text, "the ")
        state.deleteCharacter()
        try await settle(state)
        XCTAssertEqual(host.field.text, "teh")
        for key in " graicas " { state.type(String(key)) }
        try await settle(state)
        XCTAssertEqual(host.field.text, "teh gracias ")
        host.field.documentIdentifier = UUID()
        state.deleteCharacter()
        try await settle(state)
        XCTAssertEqual(host.field.text, "teh gracias")
    }

    @MainActor func testSpecialFieldsAndUserChoiceRemainVerbatim() {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        let key = TypingCorrection.preferenceKey
        let prior = UserDefaults.standard.object(forKey: key)
        defer { restorePreference(prior); state.disappear() }
        func typo() { for key in "teh " { state.type(String(key)) } }
        host.field.keyboardType = .emailAddress
        typo()
        host.field.keyboardType = .default
        host.field.autocorrectionType = .no
        typo()
        host.field.autocorrectionType = .default
        host.field.isSecureTextEntry = true
        typo()
        host.field.isSecureTextEntry = false
        UserDefaults.standard.set(false, forKey: key)
        typo()
        XCTAssertEqual(host.field.text, "teh teh teh teh ")
    }
}

#if NEXTBUBBLE_HOSTED
private final class SlowService: URLProtocol {
    static let lock = NSLock()
    static var attempts = 0
    static var pending: [SlowService] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {
        Self.lock.withLock { Self.pending.removeAll { $0 === self } }
    }
    override func startLoading() {
        Self.lock.withLock {
            Self.attempts += 1
            Self.pending.append(self)
        }
    }
    static func timeOut() {
        let requests = lock.withLock {
            defer { pending.removeAll() }
            return pending
        }
        for item in requests { item.client?.urlProtocol(item, didFailWithError: URLError(.timedOut)) }
    }
}

private final class BusyService: URLProtocol {
    static let lock = NSLock()
    static var attempts = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lock.withLock { Self.attempts += 1 }
        let response = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"error":"capacity"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension TypingTests {
    private func profile() -> LiveSession {
        let limits = Allowance(reply: 3, guidance: 1, translation: 10)
        let account = LiveAccount(accountID: UUID(), paid: false, productID: nil, remaining: limits,
            cap: limits, plus: limits, expires: Date().addingTimeInterval(60), reset: Date())
        return LiveSession(token: UUID().uuidString, account: account, host: LiveService.host, consent: true)
    }

    @MainActor func testCorrectingAScreenshotStaysLocalAndCannotOverwriteNewerContent() throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board)
        state.owner = field
        defer {
            state.disappear()
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
            UIPasteboard.remove(withName:board.name)
        }
        let item = ChatCapture(title:"Mira", lines:[
            .init(speaker:.me,text:"i finish work at 3"),
            .init(speaker:.them,text:"coffee at 3 by the station?"),
            .init(speaker:.unknown,text:"excluded")])
        try ChatCaptureInbox.publish(item)
        state.appear()
        state.openCaptureReview()
        let line = item.lines[0]
        XCTAssertFalse(state.editLine(in:item, lineID:line.id, text:"  "))
        XCTAssertFalse(state.editLine(in:item, lineID:line.id, text:String(repeating:"a", count:601)))
        XCTAssertTrue(state.editLine(in:item, lineID:line.id, text:"  i finish work at 5  "))
        let fixed = try XCTUnwrap(state.captureReview)
        XCTAssertEqual(fixed.thread.turns.map(\.text),["i finish work at 5","coffee at 3 by the station?"])
        XCTAssertFalse(state.editLine(in:item, lineID:line.id, text:"late editor"))
        state.swapCaptureSpeakers(in:fixed)
        XCTAssertEqual(state.captureReview?.lines.map(\.speaker),[.them,.me,.unknown])
        XCTAssertEqual(try ChatCaptureInbox.latest(),state.captureReview)
        XCTAssertEqual(state.captureReview?.capturedAt,item.capturedAt)
        XCTAssertFalse(try XCTUnwrap(state.captureReview).canSuggestAutomatically)
        state.backToKeys()
        state.openCaptureReview()
        XCTAssertEqual(state.captureReview?.lines[0].text,"i finish work at 5")
        XCTAssertEqual(field.field.text,"")
        XCTAssertFalse(state.chat.isBusy)
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        let swapped = try XCTUnwrap(state.captureReview)
        let fresh = ChatCapture(title:"Another chat",lines:[.init(speaker:.them,text:"hello")])
        try ChatCaptureInbox.publish(fresh)
        XCTAssertFalse(state.editLine(in:swapped, lineID:line.id, text:"ignore me"))
        XCTAssertNil(state.captureReview)
        XCTAssertEqual(state.waitingCapture, fresh)
        XCTAssertEqual(try ChatCaptureInbox.latest(), fresh)
    }

    @MainActor func testChangingReadingLanguageInvalidatesOpenQuestionWithoutEditingDraft() throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board)
        state.owner = field
        defer {
            state.disappear()
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
            UIPasteboard.remove(withName:board.name)
        }
        var settings = Preferences(preferredLanguages:["en","es"])
        try Vault.save(settings)
        field.field.insertText("draft to keep")
        state.appear()
        state.pasteAndSuggest("yeah")
        XCTAssertEqual(state.replyInput, "yeah")
        XCTAssertEqual(state.chat.coachError, KeyboardState.missingQuestion)
        state.refreshPreferences()
        XCTAssertEqual(state.replyInput, "yeah")
        settings.setExplanationLanguage(.es)
        try Vault.save(settings)
        state.refreshPreferences()
        XCTAssertEqual(state.preferences.primary, .es)
        XCTAssertFalse(state.showsInlineReplies || state.reviewing)
        XCTAssertNil(state.replyInput)
        XCTAssertNil(state.chat.replyContext)
        XCTAssertNil(state.chat.coachError)
        XCTAssertEqual(field.field.text, "draft to keep")
        XCTAssertTrue(state.hasEditableDraft)
    }

    @MainActor func testQuestionIsBoundToOneCopyAndOneField() throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board)
        state.owner = field
        let marker = "lastAutomaticPasteboardVersion"
        let prior = UserDefaults.standard.object(forKey: marker)
        defer {
            state.disappear()
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
            UserDefaults.standard.set(prior,forKey:marker)
            UIPasteboard.remove(withName:board.name)
        }
        var settings = Preferences()
        settings.setAutomaticReplies(true, pasteboardVersion:board.changeCount)
        try Vault.save(settings)
        state.appear()
        state.pasteAndSuggest("yeah")
        board.string = "Please stop contacting me"
        var prompted = false
        state.openClipboardIfEnabled { copy in
            prompted = true
            state.openReply()
            return copy.string
        }
        XCTAssertTrue(prompted)
        state.openClipboardIfEnabled { _ in XCTFail("Interrupted the question editor"); return nil }
        XCTAssertEqual(state.replyInput,"yeah")
        state.supplyQuestion("tea?",for:"other")
        state.supplyQuestion(" ",for:"yeah")
        state.supplyQuestion(String(repeating:"x",count:601),for:"yeah")
        XCTAssertEqual(state.chat.coachError, KeyboardState.missingQuestion)
        field.field.documentIdentifier = UUID()
        state.supplyQuestion("tea?",for:"yeah")
        XCTAssertNil(state.replyInput)
        XCTAssertNil(state.chat.coaching)
        XCTAssertFalse(state.chat.isBusy)
        XCTAssertEqual(field.field.text,"")
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
    }

    @MainActor func testAutomaticSplitStopNeverStartsAHostedRequest() throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BusyService.self]
        let session = URLSession(configuration:config)
        let state = KeyboardState(pasteboard:board) { prefs in
            XCTFail("Neither a reply nor a translation should be requested")
            return AIClient(settings:prefs, session:session, voice:nil)
        }
        state.owner = field
        let marker = "lastAutomaticPasteboardVersion"
        let prior = UserDefaults.standard.object(forKey:marker)
        defer {
            state.disappear()
            session.invalidateAndCancel()
            UserDefaults.standard.set(prior,forKey:marker)
            UIPasteboard.remove(withName:board.name)
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
        }
        var settings = Preferences(preferredLanguages:["en","es"])
        settings.setAutomaticReplies(true, pasteboardVersion:board.changeCount)
        settings.automaticScreenshotsSince = Date().addingTimeInterval(-5)
        try Vault.save(settings)
        let screen = ChatCapture(title:"Example", lines:[
            .init(speaker:.me,text:"¿Podemos hablar?"),
            .init(speaker:.them,text:"No quiero que"),
            .init(speaker:.them,text:"me escribas más")
        ], clearSharedScreen:true)
        XCTAssertTrue(screen.canSuggestAutomatically)
        try ChatCaptureInbox.publish(screen)
        state.appear()
        XCTAssertTrue(state.showsInlineReplies)
        XCTAssertEqual(state.chat.coaching?.replies.count,0)
        XCTAssertNil(state.chat.replyContext)
        XCTAssertFalse(state.incoming.isBusy || state.chat.isBusy || state.chat.canRetry)
        XCTAssertTrue(state.incoming.translation.isEmpty)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        XCTAssertTrue(field.field.text.isEmpty)
    }

    @MainActor func testQuestionForIsolatedScreenOnlyUsesTheApprovedExchange() throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BusyService.self]
        let session = URLSession(configuration: config)
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board) { AIClient(settings:$0, session:session, voice:nil) }
        state.owner = field
        let marker = "lastAutomaticPasteboardVersion"
        let prior = UserDefaults.standard.object(forKey: marker)
        defer {
            state.disappear()
            session.invalidateAndCancel()
            UserDefaults.standard.set(prior,forKey:marker)
            UIPasteboard.remove(withName:board.name)
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
        }
        try Vault.save(Preferences(preferredLanguages:["en","es"]))
        let shot = try ChatCapture(title:"Example", lines:[
            .init(speaker:.unknown,text:"excluded"), .init(speaker:.them,text:"¡Sí!")]).reviewedForKeyboard()
        try ChatCaptureInbox.publish(shot)
        state.appear()
        state.openCaptureReview()
        typealias Heights = KeyboardViewController.Heights
        XCTAssertEqual(Heights.height(for:state, compact:false), Heights.typing)
        state.editingCaptureLineID = shot.lines[0].id
        XCTAssertEqual(Heights.height(for:state, compact:false), Heights.panel)
        state.editingCaptureLineID = nil
        state.replyToCapture(id:shot.id)
        XCTAssertTrue(state.reviewing)
        XCTAssertEqual(Heights.height(for:state, compact:false), Heights.panel)
        XCTAssertEqual(state.replyInput, "¡Sí!")
        XCTAssertEqual(state.chat.coachError, KeyboardState.missingQuestion)
        XCTAssertFalse(state.chat.isBusy || state.incoming.isBusy || state.chat.canRetry)
        XCTAssertNil(try ChatCaptureInbox.latest())
        state.supplyQuestion("¿Un café?",for:"¡Sí!")
        let turns = try XCTUnwrap(state.chat.replyContext?.turns)
        XCTAssertEqual(turns.map(\.text),["¿Un café?","¡Sí!"])
        XCTAssertEqual(turns.map(\.speaker),[.me,.them])
        XCTAssertTrue(state.chat.thinking)
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        XCTAssertEqual(field.field.text,"")
    }

    @MainActor func testCorrectionOfClearHandoffCannotStartAutomaticallyOnReopen() throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board)
        state.owner = field
        let marker = "lastAutomaticPasteboardVersion"
        let prior = UserDefaults.standard.object(forKey: marker)
        defer {
            state.disappear()
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
            UserDefaults.standard.set(prior,forKey:marker)
            UIPasteboard.remove(withName:board.name)
        }
        var settings = Preferences()
        settings.setAutomaticReplies(true, pasteboardVersion:board.changeCount)
        settings.automaticScreenshotsSince = Date().addingTimeInterval(-5)
        try Vault.save(settings)
        let item = ChatCapture(title:"Mira", lines:[
            .init(speaker:.me,text:"leaving work at three"),
            .init(speaker:.them,text:"coffee after work?")], clearSharedScreen:true)
        XCTAssertTrue(item.canSuggestAutomatically)
        try ChatCaptureInbox.publish(item)
        field.field.insertText("x")
        state.appear()
        state.openCaptureReview()
        XCTAssertTrue(state.editLine(in:item,lineID:item.lines[0].id,text:"leaving work at five"))
        state.disappear()
        field.field.deleteBackward()
        state.appear()
        let waiting = try XCTUnwrap(state.waitingCapture)
        XCTAssertFalse(waiting.canSuggestAutomatically)
        XCTAssertEqual(waiting.lines[0].text,"leaving work at five")
        XCTAssertEqual(waiting.capturedAt,item.capturedAt)
        XCTAssertFalse(state.chat.isBusy)
        XCTAssertFalse(state.showsInlineReplies)
    }

    @MainActor func testSlowPreviewAndReplyDoNotReplayOrReplaceTheDraft() async throws {
        let user = profile()
        try user.save()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SlowService.self]
        let session = URLSession(configuration: config)
        let host = TypingHost()
        host.access = true
        let board = UIPasteboard.withUniqueName()
        let makeClient: (Preferences) -> AIClient = { AIClient(settings:$0, session:session, voice:nil) }
        let state = KeyboardState(pasteboard:board, makeClient:makeClient)
        state.owner = host
        let reply = Conversation(makeClient: makeClient)
        defer {
            reply.reset()
            state.disappear()
            session.invalidateAndCancel()
            UIPasteboard.remove(withName:board.name)
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? LiveSession.current()?.remove()
        }
        let prefs = Preferences(preferredLanguages:["en","es"])
        try Vault.save(prefs)
        SlowService.lock.withLock { SlowService.attempts = 0 }
        let draft = "I can stay for the first half"
        host.field.insertText(draft)
        state.appear()
        state.sync()
        state.prepareDraft(polish:false, to:.fr)
        reply.reply(to:"Can you make it on Saturday?", with:prefs)
        XCTAssertFalse(state.outgoing.waitingLonger)
        for _ in 0..<120 where !state.outgoing.waitingLonger || !reply.waitingLonger {
            try await Task.sleep(for:.milliseconds(50))
        }
        XCTAssertTrue(state.outgoing.waitingLonger)
        XCTAssertTrue(reply.waitingLonger)
        XCTAssertEqual(SlowService.lock.withLock { SlowService.attempts }, 2)
        SlowService.timeOut()
        for _ in 0..<100 where state.outgoing.isBusy || reply.isBusy {
            try await Task.sleep(for:.milliseconds(20))
        }
        XCTAssertEqual(state.outgoing.error, "Timed out. Try again shortly.")
        XCTAssertEqual(reply.coachError, state.outgoing.error)
        XCTAssertTrue(reply.canRetry)
        XCTAssertFalse(reply.waitingLonger)
        XCTAssertFalse(state.outgoing.waitingLonger)
        XCTAssertEqual(host.field.text, draft)
        XCTAssertEqual(SlowService.lock.withLock { SlowService.attempts }, 2)
        let retry = try XCTUnwrap(state.outgoing.translationRetryID)
        state.retryDraft(retry)
        XCTAssertTrue(state.outgoing.translating)
        XCTAssertFalse(state.outgoing.waitingLonger)
        state.outgoing.reset()
        XCTAssertEqual(host.field.text, draft)
    }

    @MainActor func testDraftRetryRequiresTheSameFieldSelectionAndApprovalAndConsumesOneTap() async throws {
        let user = profile()
        try user.save()
        let host = TypingHost()
        host.access = true
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BusyService.self]
        let session = URLSession(configuration: config)
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board) { AIClient(settings:$0, session:session, voice:nil) }
        state.owner = host
        defer {
            state.disappear()
            session.invalidateAndCancel()
            UIPasteboard.remove(withName:board.name)
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? LiveSession.current()?.remove()
        }
        try Vault.save(Preferences(preferredLanguages:["en","es"]))
        BusyService.lock.withLock { BusyService.attempts = 0 }
        let draft = "I can stay for the first half"
        host.field.insertText(draft)
        state.appear()
        func failure() async throws -> UUID {
            for _ in 0..<100 where state.outgoing.isBusy { try await Task.sleep(for:.milliseconds(20)) }
            XCTAssertFalse(state.outgoing.isBusy)
            XCTAssertTrue(state.outgoing.translation.isEmpty)
            return try XCTUnwrap(state.outgoing.translationRetryID)
        }
        func failDraft() async throws -> UUID {
            state.sync()
            state.prepareDraft(polish:false, to:.fr)
            return try await failure()
        }
        func reject(_ id: UUID, file: StaticString = #filePath, line: UInt = #line) {
            state.retryDraft(id)
            XCTAssertFalse(state.outgoing.isBusy, file:file, line:line)
            XCTAssertNil(state.outgoing.translationRetryID, file:file, line:line)
        }

        let first = try await failDraft()
        state.retryDraft(first)
        state.retryDraft(first)
        let second = try await failure()
        XCTAssertNotEqual(first, second)
        state.retryDraft(first)
        XCTAssertEqual(state.outgoing.translationRetryID, second)
        XCTAssertEqual(state.outgoing.direction?.to, .fr)
        XCTAssertEqual(state.outgoing.source, draft)
        XCTAssertTrue(state.manualDraftPreview)
        XCTAssertEqual(BusyService.lock.withLock { BusyService.attempts }, 2)

        // Simulate host changes before the next keyboard callback.
        host.field.insertText("!")
        reject(second)
        XCTAssertEqual(host.field.text, draft + "!")
        let otherDocument = try await failDraft()
        host.field.documentIdentifier = UUID()
        reject(otherDocument)
        let secure = try await failDraft()
        host.field.isSecureTextEntry = true
        reject(secure)
        host.field.isSecureTextEntry = false
        host.field.selectedText = "the first half"
        state.sync()
        state.prepareHighlight(try XCTUnwrap(state.highlight), polish:true)
        let selection = try await failure()
        XCTAssertEqual(state.outgoing.source, "the first half")
        host.field.selectedText = "the first"
        reject(selection)
        XCTAssertEqual(host.field.selectedText, "the first")
        host.field.selectedText = nil
        let changedPreferences = try await failDraft()
        var updated = try Vault.load()
        updated.myTexts = "sounds good"
        try Vault.save(updated)
        state.refreshPreferences()
        reject(changedPreferences)
        XCTAssertFalse(state.manualDraftPreview)
        let beforeShare = try await failDraft()
        let shot = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"still around?")])
        try ChatCaptureInbox.publish(shot)
        reject(beforeShare)
        XCTAssertEqual(state.waitingCapture, shot)
        XCTAssertTrue(try ChatCaptureInbox.consume(shot))
        state.refreshCapture(force:true)
        let expiredApproval = try await failDraft()
        var revoked = user
        revoked.consent = false
        try revoked.update()
        reject(expiredApproval)
        XCTAssertEqual(BusyService.lock.withLock { BusyService.attempts }, 8)
        XCTAssertEqual(host.field.text, draft + "!")
    }

    @MainActor func testTranslationRetryCannotCrossCopyFieldCaptureExpiryOrConsent() async throws {
        let user = profile()
        try user.save()
        let field = TypingHost()
        field.access = true
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BusyService.self]
        let session = URLSession(configuration: config)
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard:board) { AIClient(settings:$0, session:session, voice:nil) }
        let marker = "lastAutomaticPasteboardVersion"
        let previous = UserDefaults.standard.object(forKey: marker)
        state.owner = field
        defer {
            state.disappear()
            session.invalidateAndCancel()
            UserDefaults.standard.set(previous, forKey:marker)
            UIPasteboard.remove(withName:board.name)
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? LiveSession.current()?.remove()
        }
        try Vault.save(Preferences(preferredLanguages:["en","es"]))
        BusyService.lock.withLock { BusyService.attempts = 0 }
        state.appear()
        func failCopy() async throws -> UUID {
            state.pasteAndSuggest("¿Estás libre mañana?")
            for _ in 0..<100 where state.incoming.isBusy || state.chat.isBusy {
                try await Task.sleep(for:.milliseconds(20))
            }
            XCTAssertTrue(state.chat.canRetry)
            return try XCTUnwrap(state.incoming.translationRetryID)
        }
        let first = try await failCopy()
        let previousReply = state.chat.replyFailureID
        let current = try await failCopy()
        let currentReply = state.chat.replyFailureID
        XCTAssertNotEqual(currentReply, previousReply)
        state.retry(previousReply)
        XCTAssertFalse(state.chat.isBusy)
        state.retry(currentReply)
        XCTAssertTrue(state.chat.thinking)
        state.retry(currentReply)
        for _ in 0..<100 where state.chat.isBusy { try await Task.sleep(for:.milliseconds(20)) }
        XCTAssertTrue(state.chat.canRetry)
        XCTAssertNotEqual(state.chat.replyFailureID, currentReply)
        state.retry(currentReply)
        XCTAssertFalse(state.chat.isBusy)
        XCTAssertEqual(state.incoming.translationRetryID, current)
        XCTAssertEqual(BusyService.lock.withLock { BusyService.attempts }, 5)
        XCTAssertNotEqual(first, current)
        state.retryMeaning(first)
        XCTAssertEqual(state.incoming.translationRetryID, current)
        state.retryMeaning(current)
        state.retryMeaning(current)
        for _ in 0..<100 where state.incoming.isBusy { try await Task.sleep(for:.milliseconds(20)) }
        let retry = try XCTUnwrap(state.incoming.translationRetryID)
        XCTAssertNotEqual(retry, current)
        XCTAssertEqual(BusyService.lock.withLock { BusyService.attempts }, 6)
        field.field.documentIdentifier = UUID()
        state.retryMeaning(retry)
        XCTAssertNil(state.incoming.translationRetryID)
        let expiring = try await failCopy()
        XCTAssertTrue(state.expireContext(now: Date().addingTimeInterval(301)))
        state.retryMeaning(expiring)
        let afterShare = try await failCopy()
        let shot = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"Coffee?")])
        try ChatCaptureInbox.publish(shot)
        state.retryMeaning(afterShare)
        XCTAssertEqual(state.waitingCapture, shot)
        XCTAssertTrue(try ChatCaptureInbox.consume(shot))
        state.refreshCapture(force:true)
        let afterConsent = try await failCopy()
        var revoked = user
        revoked.consent = false
        try revoked.update()
        state.retryMeaning(afterConsent)
        XCTAssertNil(state.incoming.translationRetryID)
        XCTAssertNil(state.latestIncoming)
        XCTAssertEqual(BusyService.lock.withLock { BusyService.attempts }, 12)
        XCTAssertEqual(field.field.text, "")
    }

    @MainActor func testRecheckRequiresOriginalConsentAndCaptureLifetime() throws {
        var user = profile()
        try user.save()
        defer {
            try? Vault.eraseAccountData(host:user.host, id:user.account.accountID)
            try? user.remove()
        }
        let screen = ChatCapture(title:nil, lines:[.init(speaker:.them,text:"Coffee tomorrow?")],
                                 clearSharedScreen:true)
        XCTAssertTrue(screen.canSuggestAutomatically)
        try ChatCaptureInbox.publish(screen)
        let token = try XCTUnwrap(ChatCaptureInbox.consumeForReply(screen))
        let expired = screen.capturedAt.addingTimeInterval(ChatCapture.lifetime + 1)
        XCTAssertFalse(try token.reopen(now:expired))
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertTrue(try token.reopen())
        let restored = try XCTUnwrap(ChatCaptureInbox.latest())
        XCTAssertFalse(restored.canSuggestAutomatically)
        XCTAssertEqual(restored.capturedAt,screen.capturedAt)
        let next = try XCTUnwrap(ChatCaptureInbox.consumeForReply(restored))
        XCTAssertFalse(try token.reopen(), "The original revision cannot be reused")
        user = try user.settingConsent(false,pasteboardVersion:0)
        XCTAssertThrowsError(try next.reopen())
        user = try user.settingConsent(true,pasteboardVersion:0,automatic:false)
        XCTAssertThrowsError(try next.reopen())
        XCTAssertNil(try ChatCaptureInbox.latest())
    }

    @MainActor func testOfferedHistoryCannotFollowAnAccountSwitch() throws {
        try checkHistoryAfterAccountSwitch(nextCopy:false)
    }

    @MainActor func testNextCopyCannotCarryAnOfferAcrossAccounts() throws {
        try checkHistoryAfterAccountSwitch(nextCopy:true)
    }

    @MainActor private func checkHistoryAfterAccountSwitch(nextCopy: Bool) throws {
        let first = profile(), second = profile()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BusyService.self]
        let session = URLSession(configuration: config)
        let state = KeyboardState(pasteboard:board) { AIClient(settings:$0, session:session, voice:nil) }
        state.owner = field
        defer {
            state.disappear()
            session.invalidateAndCancel()
            try? Vault.eraseAccountData(host: first.host, id: first.account.accountID)
            try? Vault.eraseAccountData(host: second.host, id: second.account.accountID)
            try? LiveSession.current()?.remove()
            UIPasteboard.remove(withName: board.name)
        }

        try first.save()
        var settings = Preferences(preferredLanguages:["en","es"])
        settings.setAutomaticReplies(true, pasteboardVersion:board.changeCount)
        settings.automaticScreenshotsSince = Date()
        try Vault.save(settings)
        let screen = ChatCapture(title:"Mira", lines:[
            .init(speaker:.me,text:"I finish work at five"),
            .init(speaker:.them,text:"Coffee by the station?")], clearSharedScreen:true)
        let person = try XCTUnwrap(screen.conversationToKeep())
        try SavedChatStore.keychain.save(person)
        if nextCopy {
            state.appear()
            state.openReply()
            state.loadSavedChats()
            state.reply(to:"Coffee tomorrow?", savedChat:person.id)
            state.close()
            board.string = "Which entrance should I use?"
            state.openClipboardIfEnabled()
            let offer = try XCTUnwrap(state.followUp)
            try second.save()
            state.useFollowUp(id:offer.id)
            XCTAssertNil(state.followUp)
            XCTAssertNil(state.preferredChat)
            XCTAssertNil(state.chat.replyContext)
            XCTAssertFalse(state.chat.isBusy)
            return
        }
        try ChatCaptureInbox.publish(screen)
        state.appear()
        let offer = try XCTUnwrap(state.historyOffer)
        try second.save()
        state.useOfferedHistory(id:offer.id)
        XCTAssertNil(state.historyOffer)
        XCTAssertNil(state.waitingCapture)
        XCTAssertNil(state.captureAttachment)
        XCTAssertNil(state.chat.replyContext)
        XCTAssertFalse(state.chat.isBusy)
        XCTAssertNil(try ChatCaptureInbox.latest())
        try first.save()
        XCTAssertEqual(try ChatCaptureInbox.latest(), screen)
    }

    @MainActor func testSwitchWhileReviewingClearsAllPriorContext() throws {
        let first = profile(), second = profile()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard: board)
        state.owner = field
        defer {
            state.disappear()
            try? Vault.eraseAccountData(host: first.host, id: first.account.accountID)
            try? Vault.eraseAccountData(host: second.host, id: second.account.accountID)
            try? LiveSession.current()?.remove()
            UIPasteboard.remove(withName: board.name)
        }

        try first.save()
        var settings = Preferences()
        settings.myTexts = "private wording"
        try Vault.save(settings)
        let screen = ChatCapture(title: "Example", lines: [.init(speaker: .them, text: "Coffee?")])
        try ChatCaptureInbox.publish(screen)
        let person = try XCTUnwrap(screen.conversationToKeep())
        try SavedChatStore.keychain.save(person)
        state.appear()
        state.openCaptureReview()
        state.loadSavedChats()
        XCTAssertTrue(state.attachCaptureChat(id: person.id, to: screen.id))
        XCTAssertEqual(state.preferences.myTexts, settings.myTexts)
        XCTAssertTrue(state.hasWaitingCapture)
        try second.save()
        state.refreshCapture()
        XCTAssertFalse(state.reviewing)
        XCTAssertNil(state.captureReview)
        XCTAssertNil(state.captureAttachment)
        XCTAssertNil(state.waitingCapture)
        XCTAssertTrue(state.savedChats.isEmpty)
        XCTAssertTrue(state.preferences.myTexts.isEmpty)
        state.replyToCapture(id: screen.id, archiveID: person.id)
        XCTAssertNil(state.chat.replyContext)
        XCTAssertFalse(state.chat.isBusy)
        XCTAssertNil(try ChatCaptureInbox.latest())
        try first.save()
        XCTAssertEqual(try ChatCaptureInbox.latest(), screen, "Switching must not consume the old owner's capture")
    }

    @MainActor func testMixedSelectionReviewCannotCrossConsentOrProfileChanges() throws {
        for switchAccount in [false,true] {
            var current = profile()
            try current.save()
            let host = TypingHost()
            host.access = true
            let board = UIPasteboard.withUniqueName()
            let state = KeyboardState(pasteboard:board)
            state.owner = host
            defer {
                state.disappear()
                try? current.remove()
                UIPasteboard.remove(withName:board.name)
            }
            state.appear()
            let message = "ma ra7 2e2dar abel l 8, dont wait 3layye"
            host.field.selectedText = message
            state.sync()
            state.reviewSelection(try XCTUnwrap(state.highlight))
            let review = try XCTUnwrap(state.pasteReview)
            if switchAccount {
                current = profile()
                try current.save()
            } else {
                current.consent = false
                try current.update()
            }
            state.confirmSelection(review.id,includeReplies:switchAccount)
            XCTAssertNil(state.pasteReview)
            XCTAssertNil(state.latestIncoming)
            XCTAssertFalse(state.reviewing)
            XCTAssertFalse(state.chat.isBusy)
            XCTAssertFalse(state.incoming.isBusy)
            XCTAssertFalse(state.outgoing.isBusy)
            XCTAssertEqual(host.field.selectedText,message)
        }
    }

    @MainActor func testStalePasteCannotSurviveConsentChangeOrLossOfAccess() throws {
        var current = profile()
        try current.save()
        let field = TypingHost()
        field.access = true
        let board = UIPasteboard.withUniqueName()
        let state = KeyboardState(pasteboard: board)
        state.owner = field
        defer {
            state.disappear()
            try? current.remove()
            UIPasteboard.remove(withName: board.name)
        }
        state.appear()
        state.pasteAndSuggest("private https://synthetic.invalid")
        let review = try XCTUnwrap(state.pasteReview)
        current.consent = false
        try current.update()
        state.confirmPaste(id: review.id)
        XCTAssertNil(state.pasteReview)
        XCTAssertNil(state.latestIncoming)
        XCTAssertFalse(state.reviewing)
        XCTAssertFalse(state.chat.isBusy)
        state.pasteAndSuggest("private https://synthetic.invalid")
        XCTAssertNotNil(state.pasteReview)
        field.access = false
        state.refreshCapture()
        XCTAssertNil(state.pasteReview)
        XCTAssertFalse(state.reviewing)
        state.type("k")
        XCTAssertEqual(field.field.text, "k")
    }

    @MainActor func testSwitchDuringClipboardPromptDiscardsThatCopy() throws {
        let first = profile(), second = profile()
        let board = UIPasteboard.withUniqueName()
        let field = TypingHost()
        field.access = true
        let state = KeyboardState(pasteboard: board)
        state.owner = field
        let marker = "lastAutomaticPasteboardVersion"
        let prior = UserDefaults.standard.object(forKey: marker)
        UserDefaults.standard.removeObject(forKey: marker)
        defer {
            state.disappear()
            try? Vault.eraseAccountData(host: first.host, id: first.account.accountID)
            try? Vault.eraseAccountData(host: second.host, id: second.account.accountID)
            try? LiveSession.current()?.remove()
            UserDefaults.standard.set(prior, forKey: marker)
            UIPasteboard.remove(withName: board.name)
        }
        var settings = Preferences()
        settings.setAutomaticReplies(true, pasteboardVersion: board.changeCount)
        for login in [second, first] {
            try login.save()
            try Vault.save(settings)
        }
        state.appear()
        board.string = "Please stop messaging me"
        var prompted = false
        state.openClipboardIfEnabled { copy in
            prompted = true
            do { try second.save() } catch { XCTFail("Could not switch test profile") }
            return copy.string
        }
        XCTAssertTrue(prompted)
        XCTAssertNil(state.latestIncoming)
        XCTAssertNil(state.chat.coaching)
        state.openClipboardIfEnabled { _ in XCTFail("Read a previous profile's clipboard"); return nil }
    }
}
#endif
