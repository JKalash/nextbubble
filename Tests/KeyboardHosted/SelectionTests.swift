import XCTest
import UIKit
@testable import KeyboardHost

@MainActor private final class SelectionProxy: NSObject, UITextDocumentProxy {
    // A one-line UITextField silently turns paragraph breaks into spaces.
    let field = UITextView()
    var documentIdentifier = UUID()
    var documentInputMode: UITextInputMode? { nil }
    var keyboardType: UIKeyboardType = .default
    var isSecureTextEntry = false
    var documentContextBeforeInput: String? {
        guard let range = field.selectedTextRange,
              let prefix = field.textRange(from:field.beginningOfDocument, to:range.start) else { return nil }
        return field.text(in:prefix)
    }
    var documentContextAfterInput: String? {
        guard let range = field.selectedTextRange,
              let suffix = field.textRange(from:range.end, to:field.endOfDocument) else { return nil }
        return field.text(in:suffix)
    }
    var selectedText: String? {
        guard let range = field.selectedTextRange, !range.isEmpty else { return nil }
        return field.text(in:range)
    }
    var hasText: Bool { field.hasText }
    func select(_ text:String) {
        field.text = "before \(text) after"
        let start = field.position(from:field.beginningOfDocument,offset:7)!
        let end = field.position(from:start,offset:text.utf16.count)!
        field.selectedTextRange = field.textRange(from:start,to:end)
        XCTAssertEqual(selectedText,text)
    }
    var nextInsertion: ((String) -> Void)?
    func insertText(_ value:String) {
        if let action = nextInsertion {
            nextInsertion = nil
            action(value)
        } else { field.insertText(value) }
    }
    var afterFirstDeletion: (() -> Void)?
    func deleteBackward() {
        field.deleteBackward()
        let callback = afterFirstDeletion
        afterFirstDeletion = nil
        callback?()
    }
    func adjustTextPosition(byCharacterOffset offset:Int) { XCTFail("Unexpected cursor move") }
    func setMarkedText(_ markedText:String,selectedRange:NSRange) { XCTFail("Unexpected marked text") }
    func unmarkText() { XCTFail("Unexpected unmark") }
}

@MainActor private final class SelectionHost: UIInputViewController {
    let proxy = SelectionProxy()
    var access = true
    override var textDocumentProxy: UITextDocumentProxy { proxy }
    override var hasFullAccess: Bool { access }
    override var needsInputModeSwitchKey: Bool { false }
}

#if NEXTBUBBLE_HOSTED
final class HostedAutomaticAccessTests: XCTestCase {
    @MainActor func testInactivePlanSkipsPrivateCopyAndSelectionButKeepsTypingAndPractice() async throws {
        let board = UIPasteboard.withUniqueName()
        let marker = "lastAutomaticPasteboardVersion"
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: marker)
        defaults.removeObject(forKey: marker)
        defer { defaults.set(previous, forKey: marker); UIPasteboard.remove(withName: board.name) }
        let zero = Allowance(reply: 0, guidance: 0, translation: 0)
        let account = LiveAccount(accountID: UUID(), paid: false, productID: nil, remaining: zero,
                                  cap: zero, plus: zero, expires: Date().addingTimeInterval(60), reset: Date(),
                                  billingCustomerID: UUID(), proRequired: true)
        var login = LiveSession(token: UUID().uuidString, account: account, host: Vault.host, consent: true)
        try login.save()
        defer { try? login.remove() }
        var prefs = Preferences(preferredLanguages: ["en", "es"])
        prefs.setAutomaticReplies(true, pasteboardVersion: board.changeCount)
        prefs.automaticSelections = true
        try Vault.save(prefs)
        XCTAssertTrue(prefs.liveRepliesAvailable)
        XCTAssertFalse(prefs.automaticHelpAvailable)
        let host = SelectionHost()
        let state = KeyboardState(pasteboard: board) { settings in
            XCTFail("No AI request should start")
            return AIClient(settings: settings)
        }
        state.owner = host
        state.appear()
        defer { state.disappear() }
        board.string = "New private copy"
        state.openClipboardIfEnabled { _ in XCTFail("Inactive account read the clipboard"); return nil }
        XCTAssertEqual(defaults.integer(forKey: marker), board.changeCount)
        XCTAssertNil(state.latestIncoming)

        let sample = KeyboardPracticeSample.cinema
        board.setItems([["public.utf8-plain-text": sample.message, KeyboardPracticeSample.marker: Data(sample.rawValue.utf8)]])
        state.openClipboardIfEnabled()
        XCTAssertEqual(state.chat.practice, sample)
        state.dismissSuggestions()
        state.type("hello")
        XCTAssertEqual(host.proxy.field.text, "hello")

        login.account.billingVerificationPending = true
        try login.update()
        XCTAssertTrue(prefs.automaticHelpAvailable, "A pending renewal can still be checked")
        host.proxy.select("¿Vamos al cine mañana?")
        state.sync()
        XCTAssertNotNil(state.highlight)
        login.account.billingVerificationPending = nil
        try login.update()
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertFalse(state.showsInlineReplies)
        XCTAssertNil(state.latestIncoming)
    }
}
#else
private final class SelectionAI: URLProtocol {
    static let lock = NSLock()
    static var requests: [String] = []
    override class func canInit(with request:URLRequest) -> Bool { true }
    override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let data = request.httpBody ?? {
            let stream = request.httpBodyStream!
            stream.open()
            defer { stream.close() }
            return try! JSONSerialization.data(withJSONObject:JSONSerialization.jsonObject(with:stream))
        }()
        Self.lock.withLock { Self.requests.append(String(decoding:data,as:UTF8.self)) }
        let body = try! JSONSerialization.jsonObject(with:data) as! [String:Any]
        let payload: Data
        if body["stream"] as? Bool == true {
            let messages = body["messages"] as! [[String:String]]
            let result = messages.last!["content"]!.contains("2e2dar") ? "I can’t make it before 8, don’t wait for me" :
                messages.last!["content"]! == "yalla habibi can we meet" ? "yalla hbb can we meet?" :
                messages[0]["content"]!.contains("Lightly clean up") ? "can we meet?" :
                messages.last!["content"]! == "Can we meet tomorrow?" ? "¿Quedamos mañana?" : "Are you free tomorrow?"
            payload = Data("data: {\"choices\":[{\"delta\":{\"content\":\"\(result)\"}}]}\n\ndata: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n".utf8)
        } else {
            let mixed = String(decoding: data, as: UTF8.self).contains("still collecting marigolds?")
            let replies = mixed ? ["sure habibi", "okay habibi", "thanks habibi"] : ["¿A qué hora?","Puede ser","Otro día"]
            let choices = replies.map { ["style":"Reply","reply":$0,"meaning":"Example"] }
            let answer: [String:Any] = ["read":"Check the time","next_move":"Ask","replies":choices]
            let text = String(decoding:try! JSONSerialization.data(withJSONObject:answer),as:UTF8.self)
            payload = try! JSONSerialization.data(withJSONObject:["choices":[["message":["content":text]]]])
        }
        client?.urlProtocol(self,didReceive:HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:payload)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor private final class HighlightFixture {
    let host = SelectionHost()
    let board = UIPasteboard.withUniqueName()
    let session: URLSession
    let state: KeyboardState
    let previous: Preferences
    var requests: [String] { SelectionAI.lock.withLock { SelectionAI.requests } }
    init(automatic:Bool = false) throws {
        previous = try Vault.load()
        // Each fixture gets a new pasteboard whose change count starts over.
        UserDefaults.standard.removeObject(forKey: "lastAutomaticPasteboardVersion")
        SelectionAI.lock.withLock { SelectionAI.requests.removeAll() }
        var prefs = Preferences(preferredLanguages:["en","es"])
        prefs.apiKey = "synthetic"
        prefs.setAutomaticReplies(true,pasteboardVersion:board.changeCount)
        prefs.automaticSelections = automatic
        try Vault.save(prefs)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SelectionAI.self]
        let service = URLSession(configuration:config)
        session = service
        state = KeyboardState(pasteboard:board) { AIClient(settings:$0,session:service,voice:nil) }
        state.owner = host
        state.appear()
    }
    func select(_ text:String) {
        host.proxy.select(text)
        state.sync()
    }
    func close() {
        state.disappear()
        session.invalidateAndCancel()
        UIPasteboard.remove(withName:board.name)
        try? Vault.save(previous)
    }
    func settle(_ condition: ()->Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for:.milliseconds(20))
        }
        throw TranslateIssue("Selection did not settle. \(state.outgoing.error ?? state.chat.coachError ?? "")")
    }
}

final class SelectionTests: XCTestCase {
    @MainActor func testSavedChatPasteDoesNotReviveAnOlderCopyAfterClosing() async throws {
        let f = try HighlightFixture()
        var person = recentPerson()
        person.add(.them, "Are the doors open?", language: .en)
        let store = SavedChatStore.keychain
        defer { try? store.remove(id: person.id); f.close() }
        try store.save(person)
        let old = "Coffee at five?"
        let latest = "Which entrance should I use?"
        f.host.proxy.field.text = "My draft"
        f.state.sync()
        f.board.string = old
        f.state.openClipboardIfEnabled()
        XCTAssertEqual(f.state.latestIncoming, old)
        XCTAssertFalse(f.state.showsInlineReplies)

        f.state.openReply()
        f.state.loadSavedChats()
        f.board.string = latest
        XCTAssertTrue(f.state.acceptsPaste(f.state.pasteRevision))
        f.state.reply(to: latest, savedChat: person.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.replyAnchorText, latest)
        f.state.backToKeys()
        XCTAssertNil(f.state.latestIncoming)
        f.state.openReply()
        XCTAssertNil(f.state.replyInput)
        XCTAssertEqual(f.state.preferredChat?.id, person.id)
        f.state.reply(savedChat: person.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.chat.replyContext?.turns, person.thread.turns)
        XCTAssertFalse(f.requests.contains { $0.contains(old) })
        XCTAssertEqual(f.host.proxy.field.text, "My draft")
    }

    @MainActor func testPasteReviewKeepsExplicitChoiceButRejectsANewNamesake() async throws {
        for addedDuringReview in [true, false] {
            let f = try HighlightFixture()
            let chosen = recentPerson()
            let other = SavedChat(name: "MIRA")
            let store = SavedChatStore.keychain
            defer { try? store.remove(id: chosen.id); try? store.remove(id: other.id); f.close() }
            try store.save(chosen)
            if !addedDuringReview { try store.save(other) }
            f.state.openReply()
            f.state.loadSavedChats()
            f.state.reply(to: "ra7 2e2dar abel l 8", savedChat: chosen.id)
            let review = try XCTUnwrap(f.state.pasteReview)
            if addedDuringReview { try store.save(other) }
            f.state.confirmPaste(id: review.id)
            if addedDuringReview {
                XCTAssertNil(f.state.chat.replyContext)
                XCTAssertFalse(f.state.chat.thinking)
                XCTAssertTrue(f.requests.isEmpty)
            } else {
                try await f.settle { f.state.chat.coaching != nil }
                XCTAssertTrue(f.requests.contains { $0.contains("west entrance") })
            }
            XCTAssertNil(f.state.preferredChat)
        }
    }

    @MainActor func testMixedLanguageScreenDoesNotBorrowSimilarNamesOrForms() async throws {
        let f = try HighlightFixture()
        let store = SavedChatStore.keychain
        var first = recentPerson()
        first.add(.them, "Still around this afternoon?", language: .en)
        first.add(.me, "I finish work at five", language: .en)
        var second = SavedChat(name: "Mira R")
        second.add(.me, "The east door is unlocked", language: .en)
        try store.save(first)
        try store.save(second)
        let chosen = try store.setAddressForm(.feminine, in: first)
        let similar = try store.setAddressForm(.group, in: second)
        let lines: [ChatCapture.Line] = [
            .init(speaker: .them, text: "Still around this afternoon?"),
            .init(speaker: .me, text: "I finish work at five"),
            .init(speaker: .them, text: "¿Estás libre mañana?")
        ]
        let shot = ChatCapture(title: first.name, lines: lines, clearSharedScreen: true)
        defer {
            try? store.remove(id: first.id)
            try? store.remove(id: second.id)
            _ = try? ChatCaptureInbox.consume(shot)
            f.close()
        }
        let wrongTitle = ChatCapture(title: second.name, lines: lines)
        XCTAssertNil(CaptureContinuation.suggestedChat(for: wrongTitle, among: [chosen, similar]))
        var prefs = try Vault.load()
        prefs.automaticScreenshotsSince = shot.capturedAt.addingTimeInterval(-1)
        try Vault.save(prefs)
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force: true)
        let offer = try XCTUnwrap(f.state.historyOffer)
        XCTAssertTrue(f.requests.isEmpty)
        f.state.useOfferedHistory(id: offer.id)
        try await f.settle { f.state.chat.coaching != nil && !f.state.incoming.isBusy }
        XCTAssertEqual(f.state.chat.replyLanguage, .es)
        XCTAssertTrue(f.requests.contains { $0.contains("west entrance") && $0.contains("feminine singular") })
        XCTAssertFalse(f.requests.contains { $0.contains("east door") || $0.contains(SavedChat.AddressForm.group.instruction) })
        f.host.proxy.documentIdentifier = UUID()
        f.state.sync()
        XCTAssertNil(f.state.captureHistoryName)
        XCTAssertNil(f.state.chat.replyContext)
        XCTAssertNil(f.state.preferredChat)
    }

    @MainActor func testSavedInlineContextDiesBeforeGuidanceInProtectedFields() async throws {
        for secure in [false, true] {
            let f = try HighlightFixture()
            let (person, _) = try matchedScreen(f)
            defer { try? SavedChatStore.keychain.remove(id: person.id); f.close() }
            let offer = try XCTUnwrap(f.state.historyOffer)
            f.state.useOfferedHistory(id: offer.id)
            try await f.settle { f.state.chat.coaching != nil }
            let count = f.requests.count
            if secure { f.host.proxy.isSecureTextEntry = true }
            else { f.host.proxy.keyboardType = .emailAddress }
            f.state.requestGuidance()
            XCTAssertNil(f.state.chat.replyContext)
            XCTAssertFalse(f.state.chat.thinking)
            XCTAssertNil(f.state.preferredChat)
            f.host.proxy.keyboardType = .default
            f.host.proxy.isSecureTextEntry = false
            f.state.requestGuidance()
            XCTAssertFalse(f.state.chat.thinking)
            XCTAssertEqual(f.requests.count, count)
        }
    }

    @MainActor func testAddressChangesCancelQueuedInsertionAndRestoreDraft() async throws {
        for replace in [false, true] {
            let store = SavedChatStore.keychain
            let person = recentPerson()
            try store.save(person)
            let current = try store.setAddressForm(.feminine, in: person)
            let f = try HighlightFixture()
            defer { try? store.remove(id: person.id); f.close() }
            let draft = replace ? "my own draft" : ""
            f.host.proxy.field.text = draft
            f.state.sync()
            f.state.openReply()
            f.state.loadSavedChats()
            f.state.reply(to: "Which entrance should I use?", savedChat: person.id)
            try await f.settle { f.state.chat.coaching != nil }
            XCTAssertTrue(try XCTUnwrap(f.requests.last).contains("feminine singular"))
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.chooseReply(suggestion.reply, captureID: nil)
            if replace {
                let choice = try XCTUnwrap(f.state.placement)
                f.host.proxy.afterFirstDeletion = {
                    _ = try? store.setAddressForm(.group, in: current)
                }
                f.state.confirmPlacement(id: choice.id, replace: true)
            } else {
                _ = try store.setAddressForm(.group, in: current)
            }
            try await f.settle { !f.state.editing }
            XCTAssertEqual(try store.load(id: person.id)?.addressForm, .group)
            XCTAssertEqual(f.host.proxy.field.text, draft)
            XCTAssertNil(f.state.preferredChat)
            XCTAssertNil(f.state.chat.replyContext)
            XCTAssertFalse(f.state.canRemember)
        }
    }

    @MainActor func testNewDuplicateRequiresChoosingFromRefreshedRows() async throws {
        let store = SavedChatStore.keychain
        let first = recentPerson()
        var other = SavedChat(name: "MIRA")
        other.add(.me, "The east door is unlocked", language: .en)
        defer { try? store.remove(id: first.id); try? store.remove(id: other.id) }
        let f = try await editedSuggestion(for: first)
        defer { f.close() }
        f.host.proxy.field.text = ""
        f.state.sync()
        f.state.openReply()
        XCTAssertEqual(f.state.preferredChat?.id, first.id)
        let count = f.requests.count
        try store.save(other)
        try store.setAddressForm(.masculine, in: other)
        f.state.reply(to: "Which entrance should I use?", savedChat: first.id)
        XCTAssertNil(f.state.preferredChat)
        XCTAssertNil(f.state.chat.replyContext)
        XCTAssertFalse(f.state.chat.thinking)
        XCTAssertEqual(f.requests.count, count)
        f.state.loadSavedChats()
        f.state.reply(to: "Which entrance should I use?", savedChat: other.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count, count + 1)
        let request = try XCTUnwrap(f.requests.last)
        XCTAssertTrue(request.contains("east door"))
        XCTAssertTrue(request.contains("masculine singular"))
        XCTAssertFalse(request.contains("west entrance"))
        XCTAssertNil(f.state.preferredChat)
    }

    @MainActor func testManualScreenshotPickerCannotApproveLateDuplicate() throws {
        let f = try HighlightFixture()
        let (person, shot) = try matchedScreen(f, automatic: false)
        let duplicate = SavedChat(name: "mira")
        let store = SavedChatStore.keychain
        defer {
            try? store.remove(id: person.id)
            try? store.remove(id: duplicate.id)
            _ = try? ChatCaptureInbox.consume(shot)
            f.close()
        }
        f.state.openCaptureReview()
        f.state.loadSavedChats()
        try store.save(duplicate)
        XCTAssertFalse(f.state.attachCaptureChat(id: person.id, to: shot.id))
        XCTAssertNil(f.state.captureAttachment)
        XCTAssertTrue(f.requests.isEmpty)
        f.state.loadSavedChats()
        XCTAssertTrue(f.state.attachCaptureChat(id: person.id, to: shot.id))
        try store.setAddressForm(.group, in: person)
        f.state.replyToCapture(id: shot.id, archiveID: person.id)
        XCTAssertNil(f.state.captureAttachment)
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertEqual(try ChatCaptureInbox.latest(), shot)
    }

    @MainActor func testLooseScreenshotCannotMakeAnOldQuestionCurrent() async throws {
        let f = try HighlightFixture()
        let store = SavedChatStore.keychain
        var person = SavedChat(name: "Mira")
        person.add(.me, "Should I cancel the trip?", language: .en)
        try store.save(person)
        try store.setAddressForm(.group, in: person)
        let shot = ChatCapture(title: person.name, lines: [.init(speaker: .them, text: "yeah 😅")])
        defer { try? store.remove(id: person.id); _ = try? ChatCaptureInbox.consume(shot); f.close() }
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force: true)
        f.state.openCaptureReview()
        f.state.loadSavedChats()
        XCTAssertTrue(f.state.attachCaptureChat(id: person.id, to: shot.id))
        f.state.replyToCapture(id: shot.id, archiveID: person.id)
        XCTAssertFalse(f.state.chat.thinking)
        XCTAssertEqual(f.state.chat.coachError, KeyboardState.missingQuestion)
        guard f.state.chat.coachError == KeyboardState.missingQuestion else { return }
        XCTAssertTrue(f.requests.isEmpty)
        f.state.supplyQuestion("Should I bring a raincoat?", for: "yeah 😅")
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count, 1)
        let request = try XCTUnwrap(f.requests.last)
        XCTAssertTrue(request.contains("bring a raincoat"))
        XCTAssertFalse(request.contains("cancel the trip"))
        XCTAssertFalse(request.contains(SavedChat.AddressForm.group.instruction))
        XCTAssertNil(f.state.captureHistoryName)
    }

    @MainActor func testErasingASettledEditWithdrawsItsObservation() async throws {
        let owner = try Vault.captureContext()
        let old = try EditMemory.load()
        defer { _ = try? EditMemory.update(owner: owner) { $0 = old } }
        try EditMemory.update(owner: owner) { $0 = EditMemory(); $0.setEnabled(true) }
        let f = try HighlightFixture()
        defer { f.close() }
        f.host.proxy.field.text = "Can we meet tomorrow?"
        f.state.sync()
        f.state.prepareDraft(polish: false, to: .es)
        try await f.settle { f.state.outgoing.finished }
        f.state.useDraftTranslation()
        try await f.settle { f.state.hasUndo && !f.state.editing }
        f.state.type(" please")
        try await f.settle { (try? EditMemory.load().pairs.count) == 1 }
        for _ in f.host.proxy.field.text! { f.state.deleteCharacter() }
        try await f.settle { (try? EditMemory.load().pairs.isEmpty) == true }
        f.state.type("a new topic")
        f.host.proxy.field.text = ""
        f.state.sync()
        XCTAssertTrue(try EditMemory.load().pairs.isEmpty)
    }

    @MainActor func testShortCorrectionsKeepTheirMixedReplyScope() async throws {
        let owner = try Vault.captureContext()
        let old = try EditMemory.load()
        defer { _ = try? EditMemory.update(owner: owner) { $0 = old } }
        try EditMemory.update(owner: owner) { $0 = EditMemory(); $0.setEnabled(true) }
        // Each reply by itself has only one recognizable word. Keep the
        // approved conversation's scope without storing the incoming text.
        for (index, word) in ["sure", "okay", "thanks"].enumerated() {
            let f = try HighlightFixture()
            defer { f.close() }
            f.state.pasteAndSuggest("kifak habibi, still collecting marigolds?")
            try await f.settle { f.state.chat.coaching != nil }
            XCTAssertEqual(f.state.chat.replyContext?.mixed, true)
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies[index])
            if index == 2 {
                XCTAssertEqual(suggestion.reply, "thanks hbb")
                break
            }
            XCTAssertEqual(suggestion.reply, word + " habibi")
            f.state.applyInline(suggestion, captureID: nil)
            try await f.settle { f.state.hasUndo && !f.state.editing }
            for _ in "habibi" { f.state.deleteCharacter() }
            f.state.type("hbb")
            XCTAssertEqual(f.host.proxy.field.text, word + " hbb")
            f.host.proxy.field.text = ""
            f.state.sync()
            try await f.settle { (try? EditMemory.load().pairs.count) == index + 1 }
            let pair = try XCTUnwrap(EditMemory.load().pairs.first)
            XCTAssertTrue(pair.mixed)
            XCTAssertEqual(pair.before, word + " habibi")
            XCTAssertEqual(pair.after, word + " hbb")
        }
        let memory = try EditMemory.load()
        XCTAssertEqual(memory.styled("thanks habibi", language: .en, mixed: false), "thanks habibi")
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(memory), as: UTF8.self).contains("marigolds"))
    }

    @MainActor func testPolishKeepsTheDraftScopeWhenCleanupRemovesLanguageCues() async throws {
        let owner = try Vault.captureContext()
        let old = try EditMemory.load()
        defer { _ = try? EditMemory.update(owner: owner) { $0 = old } }
        try EditMemory.update(owner: owner) { $0 = EditMemory(); $0.setEnabled(true) }
        let f = try HighlightFixture()
        defer { f.close() }
        f.host.proxy.field.text = "yalla habibi can we meet"
        f.state.sync()
        f.state.prepareDraft(polish: true)
        try await f.settle { f.state.outgoing.finished }
        f.state.useDraftTranslation()
        try await f.settle { f.state.hasUndo && !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text, "yalla hbb can we meet?")
        f.state.type("?")
        f.host.proxy.field.text = ""
        f.state.sync()
        try await f.settle { (try? EditMemory.load().pairs.count) == 1 }
        let pair = try XCTUnwrap(EditMemory.load().pairs.first)
        XCTAssertEqual(pair.source, .polish)
        XCTAssertTrue(pair.mixed)
        XCTAssertEqual(pair.after, "yalla hbb can we meet??")
    }

    @MainActor func testEditedSuggestionLearnsWithoutApprovalsOrOrdinaryDrafts() async throws {
        let owner = try Vault.captureContext()
        let old = try EditMemory.load()
        defer { _ = try? EditMemory.update(owner: owner) { $0 = old } }
        let grant = try EditMemory.update(owner: owner) { $0 = EditMemory(); $0.setEnabled(true) }
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.type("ordinary draft")
        f.host.proxy.field.text = ""
        f.state.sync()
        f.host.proxy.field.text = "Can we meet tomorrow?"
        f.state.sync()
        f.state.prepareDraft(polish: false, to: .es)
        try await f.settle { f.state.outgoing.finished }
        f.state.useDraftTranslation()
        try await f.settle { f.state.hasUndo && !f.state.editing }
        XCTAssertTrue(try EditMemory.load().pairs.isEmpty)
        let before = f.host.proxy.field.text!
        f.state.type(" please")
        f.host.proxy.field.text = ""
        f.state.sync()
        try await f.settle { (try? EditMemory.load().pairs.count) == 1 }
        let pair = try XCTUnwrap(EditMemory.load().pairs.first)
        XCTAssertEqual(pair.before,before)
        XCTAssertEqual(pair.after,before+" please")
        XCTAssertEqual(pair.source,.translation)
        XCTAssertEqual(pair.language,.es)
        try EditMemory.update(owner:owner) { $0.remove(pair.id) }
        try EditMemory.update(owner:owner,permission:grant.permission) { $0.learn(pair) }
        XCTAssertTrue(try EditMemory.load().pairs.isEmpty)
    }


    @MainActor func testOnlyVerifiedStyleEditsTeachFromAnInsertion() async throws {
        let owner = try Vault.captureContext()
        let old = try TypingStyle.load()
        defer { _ = try? TypingStyle.update(owner: owner) { $0 = old } }
        try TypingStyle.update(owner: owner) { $0 = TypingStyle(); $0.setEnabled(true) }
        let f = try HighlightFixture()
        defer { f.close() }
        f.host.proxy.field.text = "Can we meet tomorrow?"
        f.state.sync()
        f.state.prepareDraft(polish: false, to: .es)
        try await f.settle { f.state.outgoing.finished }
        f.state.useDraftTranslation()
        try await f.settle { f.state.hasUndo && !f.state.editing }
        XCTAssertEqual(try TypingStyle.load().samples, 0)
        f.state.type("?")
        f.host.proxy.field.text = ""
        f.state.sync()
        try await f.settle { (try? TypingStyle.load().samples) == 1 }
    }

    @MainActor func testOrdinaryTypingFeedsOnlyAggregateStyleAndRespectsRevocation() async throws {
        let context = try Vault.captureContext()
        let old = try TypingStyle.load()
        defer { _ = try? TypingStyle.update(owner:context) { $0 = old } }
        try TypingStyle.update(owner:context) { $0 = TypingStyle() }
        let f = try HighlightFixture()
        defer { f.close() }
        func compose(_ text: String) {
            for letter in text { f.state.type(String(letter)) }
            f.host.proxy.field.text = ""
            f.state.sync()
        }
        compose("not enabled")
        XCTAssertEqual(try TypingStyle.load().samples,0)
        let grant = try TypingStyle.update(owner:context) { $0.setEnabled(true) }
        f.state.refreshPreferences()
        f.state.sync()
        compose("marigold pls")
        compose("on my way")
        compose("where r u")
        try await f.settle { (try? TypingStyle.load().samples) == 3 }
        XCTAssertTrue(f.requests.isEmpty)
        let client = AIClient(settings: Preferences(preferredLanguages: ["en","es"]),voice:nil)
        let outgoing = client.translationPrompt(Direction(from:.en,to:.es), text:"come in")
        XCTAssertTrue(outgoing.contains("lowercase starts"))
        XCTAssertFalse(outgoing.contains("marigold"))
        XCTAssertFalse(client.translationPrompt(Direction(from:.es,to:.en)).contains("lowercase starts"))
        f.host.proxy.field.text = "pasted content"
        f.state.sync()
        compose(" more")
        f.host.proxy.isSecureTextEntry = true
        compose("my password")
        f.host.proxy.isSecureTextEntry = false
        f.host.proxy.keyboardType = .emailAddress
        compose("sensitive field")
        f.host.proxy.keyboardType = .default
        f.state.sync()
        compose("passcode 9876")
        f.host.access = false
        compose("disabled access")
        f.host.access = true
        f.state.sync()
        try await Task.sleep(for:.milliseconds(150))
        XCTAssertEqual(try TypingStyle.load().samples,3)
        try TypingStyle.update(owner:context) { $0 = TypingStyle() }
        try TypingStyle.update(owner:context,permission:grant.permission) { $0.record(DraftStyle("previous login")!) }
        XCTAssertEqual(try TypingStyle.load().samples,0)
        XCTAssertTrue(client.typingCues.isEmpty)
    }


    @MainActor private func startSpanishChat() async throws -> HighlightFixture {
        let f = try HighlightFixture()
        f.state.pasteAndSuggest("¿Estás libre mañana?")
        do {
            try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
            return f
        } catch {
            f.close()
            throw error
        }
    }

    @MainActor private func editedSuggestion(for chat: SavedChat) async throws -> HighlightFixture {
        let f = try HighlightFixture()
        do {
            try SavedChatStore.keychain.save(chat)
            f.state.openReply()
            f.state.loadSavedChats()
            f.state.reply(to:"Coffee tomorrow?", savedChat:chat.id)
            try await f.settle { f.state.chat.coaching != nil }
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.chooseReply(suggestion.reply, captureID:nil)
            try await f.settle { !f.state.editing }
            XCTAssertFalse(f.state.canRemember)
            f.state.type(" hbb")
            try await f.settle { f.state.canRemember }
            XCTAssertEqual(f.state.rememberName, chat.name)
            XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
            return f
        } catch { f.close(); throw error }
    }

    private func recentPerson() -> SavedChat {
        var person = SavedChat(name:"Mira")
        person.add(.me,"Only the west entrance is open",language:.en)
        person.remember(.init(id:UUID(),text:"after five works for me"))
        return person
    }

    @MainActor private func nextMessage(_ f: HighlightFixture, _ message: String) {
        f.host.proxy.field.text = ""
        f.state.sync()
        f.board.string = message
        f.state.openClipboardIfEnabled()
    }

    @MainActor func testScreenshotGlossPreservesAdjacentQualifiersOnly() async throws {
        let line = "voy a ir mañana a la estación de tren"
        for separated in [false, true] {
            let f = try HighlightFixture()
            let source = ChatCapture(title: "Example", lines: [
                .init(speaker: .me, text: "Should I reserve a taxi?"),
                .init(speaker: .them, text: "No"),
                .init(speaker: .them, text: "private interruption"),
                .init(speaker: .them, text: line)
            ])
            let shot = separated ? try source.forShare(excluding: [source.lines[2].id], allowAutomatic: false) :
                ChatCapture(title: "Example", lines: source.lines.enumerated().filter { $0.offset != 2 }.map(\.element))
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            try ChatCaptureInbox.publish(shot)
            f.state.refreshCapture(force: true)
            f.state.openCaptureReview()
            f.state.replyToCapture(id: shot.id)
            try await f.settle { f.state.chat.coaching != nil && !f.state.incoming.isBusy }
            let expected = separated ? line : "No\n" + line
            XCTAssertEqual(shot.replyPrompt, "Reply to “" + expected.replacingOccurrences(of: "\n", with: " ") + "”")
            XCTAssertEqual(f.state.replyAnchorText, expected)
            XCTAssertEqual(f.state.incoming.source, expected)
            let glosses = try f.requests.compactMap { text -> String? in
                let payload = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String:Any]
                guard payload?["stream"] as? Bool == true else { return nil }
                return (payload?["messages"] as? [[String:String]])?.last?["content"]
            }
            XCTAssertEqual(glosses, [expected])
            XCTAssertFalse(f.requests.contains { $0.contains("private interruption") })
        }
    }

    @MainActor func testScreenshotGlossNeverFallsBackToAnOversizeRunsLastLine() async throws {
        let f = try HighlightFixture()
        let lines = Array(repeating: String(repeating: "mañana ", count: 80), count: 11)
            + ["voy a ir mañana a la estación de tren"]
        let shot = ChatCapture(title:"Example", lines:lines.map { .init(speaker:.them,text:$0) })
        defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        f.state.replyToCapture(id:shot.id)
        try await f.settle { f.state.chat.coaching != nil && !f.state.incoming.isBusy }
        XCTAssertEqual(f.state.replyAnchorText?.components(separatedBy: "\n").count, lines.count)
        XCTAssertTrue(f.state.incoming.source.isEmpty)
        XCTAssertNil(f.state.incoming.error)
        XCTAssertEqual(f.requests.count, 1)
    }

    @MainActor func testSavedGlossUsesLinkedRunUntilANewCopy() async throws {
        let f = try HighlightFixture()
        var saved = SavedChat(name: "Mira")
        let line = "voy a ir mañana a la estación de tren"
        saved.thread.add(.them, "earlier unlinked copy", language:.en)
        saved.thread.add(.them, "No", language:.es)
        saved.thread.add(.them, line, language:.es, followsIncoming:true)
        try SavedChatStore.keychain.save(saved)
        defer { try? SavedChatStore.keychain.remove(id:saved.id); f.close() }
        f.state.openReply()
        f.state.loadSavedChats()
        f.state.reply(savedChat:saved.id)
        try await f.settle { f.state.chat.coaching != nil && !f.state.incoming.isBusy }
        XCTAssertEqual(f.state.replyAnchorText, "No\n" + line)
        XCTAssertEqual(f.state.incoming.source, "No\n" + line)
        let copy = "Mañana tengo que ir al aeropuerto"
        f.state.reply(to:copy, savedChat:saved.id)
        try await f.settle { f.state.chat.coaching != nil && !f.state.incoming.isBusy }
        XCTAssertEqual(f.state.replyAnchorText, copy)
        XCTAssertEqual(f.state.incoming.source, copy)
    }

    @MainActor func testSplitStopOnScreenshotSkipsRepliesAndAutomaticTranslation() async throws {
        for lines in [["please don’t","contact me again"], ["no vuelvas","a escribirme","por favor"],
                      ["No quiero que","me escribas más"], ["Please stop messaging me","please"]] {
            let f = try HighlightFixture()
            let shot = ChatCapture(title:"Example", lines:[.init(speaker:.me,text:"can we talk?")] +
                lines.map { .init(speaker:.them,text:$0) })
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            try ChatCaptureInbox.publish(shot)
            f.state.refreshCapture(force:true)
            f.state.openCaptureReview()
            f.state.replyToCapture(id:shot.id)
            try await f.settle { !f.state.chat.isBusy && !f.state.incoming.isBusy }
            f.state.requestGuidance()
            f.state.chat.retryApprovedContext()
            f.state.chat.refine("try again")
            try await f.settle { !f.state.chat.isBusy && !f.state.incoming.isBusy }
            XCTAssertEqual(f.state.chat.coaching?.replies.count,0,lines.joined(separator:" / "))
            XCTAssertEqual(f.requests.count,0)
            XCTAssertTrue(f.state.incoming.translation.isEmpty)
            XCTAssertNil(f.state.chat.replyContext)
            XCTAssertEqual(f.host.proxy.field.text,"")
            XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        }
    }

    @MainActor func testRepeatedAnswersNeedContextAfterAHiddenQuestion() async throws {
        let f = try HighlightFixture()
        let screen = ChatCapture(title:"Example", lines:[
            .init(speaker:.me,text:"should I cancel my ticket?"),
            .init(speaker:.me,text:"private question"),
            .init(speaker:.them,text:"maybe"),
            .init(speaker:.them,text:"yeah 😅")
        ], clearSharedScreen:true)
        let shot = try screen.forShare(excluding:[screen.lines[1].id], allowAutomatic:true)
        defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
        XCTAssertFalse(shot.canSuggestAutomatically)
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        f.state.replyToCapture(id:shot.id)
        try await f.settle { !f.state.chat.isBusy && !f.state.incoming.isBusy }
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertEqual(f.state.chat.coachError, KeyboardState.missingQuestion)
        XCTAssertEqual(f.state.replyInput, "maybe\nyeah 😅")
        f.state.supplyQuestion("should I bring my boots?", for:"maybe\nyeah 😅")
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count,1)
        let request = try XCTUnwrap(f.requests.first)
        XCTAssertTrue(request.contains("bring my boots") && request.contains("maybe") && request.contains("yeah"))
        XCTAssertFalse(request.contains("cancel my ticket") || request.contains("private question"))
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
    }

    @MainActor func testExcludedQuestionDoesNotAttachYeahToAnOlderPlan() async throws {
        let f = try HighlightFixture()
        let screen = ChatCapture(title:"Example", lines:[
            .init(speaker:.me,text:"should I cancel the trip?"),
            .init(speaker:.me,text:"choose the private route?"),
            .init(speaker:.them,text:"yeah 😅")
        ], clearSharedScreen:true)
        let shot = try screen.forShare(excluding:[screen.lines[1].id], allowAutomatic:true)
        defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
        XCTAssertTrue(shot.needsQuestion)
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        f.state.replyToCapture(id:shot.id)
        try await f.settle { !f.state.chat.isBusy && !f.state.incoming.isBusy }
        XCTAssertEqual(f.state.chat.coachError, KeyboardState.missingQuestion)
        XCTAssertTrue(f.requests.isEmpty)
        guard f.requests.isEmpty else { return }
        XCTAssertTrue(f.state.reviewing)
        f.state.supplyQuestion("should I bring a raincoat?",for:"yeah 😅")
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count,1)
        let request = try XCTUnwrap(f.requests.first)
        XCTAssertTrue(request.contains("bring a raincoat"))
        XCTAssertFalse(request.contains("cancel the trip") || request.contains("private route"))
        XCTAssertEqual(f.host.proxy.field.text,"")
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
    }

    @MainActor func testSamNeedsTheQuestionUntilTheScreenshotIsReviewed() async throws {
        let f = try HighlightFixture()
        let answer = "yeah 😅"
        let question = "should I invite jake?"
        let shot = ChatCapture(title:"Sam", lines:[
            .init(speaker:.me,text:"hike saturday or sunday?"),
            .init(speaker:.them,text:"sunday’s better"),
            .init(speaker:.them,text:question),
            .init(speaker:.them,text:answer)
        ])
        defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }

        nextMessage(f,answer)
        try await f.settle { !f.state.chat.isBusy && !f.state.incoming.isBusy }
        XCTAssertEqual(f.state.chat.coachError, KeyboardState.missingQuestion)
        XCTAssertEqual(f.state.replyInput,answer)
        XCTAssertNil(f.state.chat.coaching)
        XCTAssertTrue(f.requests.isEmpty)
        guard f.requests.isEmpty else { return }

        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        f.state.changeCaptureSpeaker(in:shot.id,lineID:shot.lines[2].id)
        XCTAssertEqual(f.state.captureReview?.lines[2].speaker,.me)
        XCTAssertTrue(f.requests.isEmpty)
        f.state.replyToCapture(id:shot.id)
        try await f.settle { f.state.chat.coaching != nil }
        let context = try XCTUnwrap(f.state.chat.replyContext)
        XCTAssertEqual(context.turns.map(\.speaker),[.me,.them,.me,.them])
        XCTAssertEqual(context.turns.map(\.text),shot.lines.map(\.text))
        XCTAssertEqual(f.requests.count,1)
        let request = try XCTUnwrap(f.requests.first)
        XCTAssertTrue(request.contains(question))
        XCTAssertTrue(request.contains(answer))
        XCTAssertEqual(f.host.proxy.field.text,"")
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
    }

    @MainActor func testFollowingCopyUsesSavedHistoryOnlyOnAnExplicitTap() async throws {
        for expanded in [false,true] {
            let mira = recentPerson()
            defer { try? SavedChatStore.keychain.remove(id:mira.id) }
            let f = try await editedSuggestion(for:mira)
            defer { f.close() }
            let originalCount = f.requests.count
            let message = "Which entrance should I use?"
            nextMessage(f,message)
            try await f.settle { f.state.chat.coaching != nil }
            let option = try XCTUnwrap(f.state.followUp)
            XCTAssertNil(f.state.preferredChat)
            XCTAssertNil(f.state.savedChatName)
            XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text),[message])
            XCTAssertEqual(f.requests.count,originalCount + 1)
            let first = try XCTUnwrap(f.requests.last)
            for excluded in ["Mira","west entrance","after five","Coffee tomorrow","hbb"] {
                XCTAssertFalse(first.contains(excluded))
            }
            if expanded { f.state.openReply() }
            f.state.useFollowUp(id:option.id)
            try await f.settle { f.state.chat.coaching != nil }
            f.state.useFollowUp(id:option.id)
            XCTAssertNil(f.state.followUp)
            XCTAssertEqual(f.state.reviewing,expanded)
            XCTAssertTrue(f.state.showsInlineReplies)
            XCTAssertEqual(f.state.savedChatName,mira.name)
            XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text),["Only the west entrance is open",message])
            XCTAssertEqual(f.requests.count,originalCount + 2)
            let request = try XCTUnwrap(f.requests.last)
            XCTAssertTrue(request.contains("west entrance"))
            XCTAssertTrue(request.contains("after five"))
            XCTAssertFalse(request.contains("Coffee tomorrow"))
            XCTAssertFalse(request.contains("hbb"))
            XCTAssertEqual(f.host.proxy.field.text,"")
            XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id),mira)
        }
    }

    @MainActor func testUsingRecentHistoryKeepsTheTranslationAndOnlyRequestsReplies() async throws {
        let mira = recentPerson()
        defer { try? SavedChatStore.keychain.remove(id:mira.id) }
        let f = try await editedSuggestion(for:mira)
        defer { f.close() }
        let originalCount = f.requests.count
        nextMessage(f,"¿Estás libre mañana?")
        try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.incoming.translation,"Are you free tomorrow?")
        XCTAssertEqual(f.requests.count,originalCount + 2)
        XCTAssertFalse(f.requests.dropFirst(originalCount).contains { $0.contains("west entrance") })
        let option = try XCTUnwrap(f.state.followUp)
        f.state.useFollowUp(id:option.id)
        try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.incoming.translation,"Are you free tomorrow?")
        XCTAssertEqual(f.requests.count,originalCount + 3)
        XCTAssertTrue(try XCTUnwrap(f.requests.last).contains("west entrance"))
    }

    @MainActor func testNextCopySkipsRecentHistoryOnAcknowledgementStopOrDraft() async throws {
        for event in ["yeah","yeah 😅","Please stop messaging me","draft","other field","other person","ignored"] {
            let mira = recentPerson()
            let duplicate = SavedChat(name:"mira")
            defer {
                try? SavedChatStore.keychain.remove(id:mira.id)
                try? SavedChatStore.keychain.remove(id:duplicate.id)
            }
            let f = try await editedSuggestion(for:mira)
            defer { f.close() }
            let before = f.requests.count
            if event == "other field" { f.host.proxy.documentIdentifier = UUID() }
            if event == "other person" { try SavedChatStore.keychain.save(duplicate) }
            if event == "draft" { f.state.pasteAndSuggest("What time are you free?") }
            else if event == "ignored" {
                nextMessage(f,"Which entrance should I use?")
                XCTAssertNotNil(f.state.followUp)
                nextMessage(f,"Are you still around?")
            } else { nextMessage(f,event) }
            XCTAssertNil(f.state.followUp,event)
            XCTAssertNil(f.state.preferredChat,event)
            if event == "yeah" || event == "yeah 😅" || event == "Please stop messaging me" {
                XCTAssertEqual(f.requests.count,before)
            }
        }
    }

    @MainActor func testDelayedFollowUpCannotAuthorizeNewContext() async throws {
        for event in ["field","copy","screenshot","timeout","settings","access","revision","removed","duplicate","selection","closed","protected"] {
            let mira = recentPerson()
            let duplicate = SavedChat(name:"MIRA")
            let shot = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"At the park?")])
            defer {
                try? SavedChatStore.keychain.remove(id:mira.id)
                try? SavedChatStore.keychain.remove(id:duplicate.id)
                _ = try? ChatCaptureInbox.consume(shot)
            }
            let f = try await editedSuggestion(for:mira)
            defer { f.close() }
            nextMessage(f,"Which entrance should I use?")
            try await f.settle { f.state.chat.coaching != nil }
            let option = try XCTUnwrap(f.state.followUp,event)
            let count = f.requests.count
            switch event {
            case "field": f.host.proxy.documentIdentifier = UUID()
            case "copy": f.board.string = "Newer copy"
            case "screenshot": try ChatCaptureInbox.publish(shot)
            case "timeout": _ = f.state.expireContext(now:Date().addingTimeInterval(301))
            case "settings":
                var prefs = try Vault.load()
                prefs.apiKey = ""
                try Vault.save(prefs)
            case "access": f.host.access = false
            case "revision": _ = try SavedChatStore.keychain.append(id:mira.id,speaker:.me,text:"Changed",language:.en)
            case "removed":
                try SavedChatStore.keychain.remove(id:mira.id)
                f.state.refreshCapture(force:true)
                XCTAssertNil(f.state.followUp)
                XCTAssertNotNil(f.state.chat.coaching)
            case "duplicate": try SavedChatStore.keychain.save(duplicate)
            case "selection": f.host.proxy.select("Different")
            case "closed": f.state.dismissSuggestions()
            default: f.host.proxy.isSecureTextEntry = true
            }
            f.state.useFollowUp(id:option.id)
            XCTAssertNil(f.state.followUp,event)
            XCTAssertNil(f.state.savedChatName,event)
            XCTAssertEqual(f.requests.count,count,event)
            XCTAssertFalse(f.state.chat.thinking,event)
        }
    }

    @MainActor func testRememberUndoRestoresAllPriorExamplesAtCapacity() async throws {
        var chat = SavedChat(name:"Mira")
        for i in 0..<24 { chat.remember(.init(id:UUID(),text:"sample \(i)")) }
        let store = SavedChatStore.keychain
        defer { try? store.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        let text = f.host.proxy.field.text
        let requests = f.requests.count
        f.state.rememberWording()
        let saved = try XCTUnwrap(store.load(id:chat.id))
        XCTAssertEqual(saved.wording?.count,24)
        XCTAssertEqual(saved.wording?.last?.text,text)
        XCTAssertEqual(saved.thread,chat.thread)
        f.state.forgetRemembered()
        let restored = try XCTUnwrap(store.load(id:chat.id))
        XCTAssertEqual(restored.wording?.count,24)
        XCTAssertTrue(restored == chat)
        XCTAssertEqual(f.host.proxy.field.text,text)
        XCTAssertEqual(f.requests.count,requests)
    }

    func testForgetCannotDeleteAConcurrentEditOrRecreatedChat() throws {
        let chat = SavedChat(name: "Mira")
        let store = SavedChatStore.keychain
        defer { try? store.remove(id: chat.id) }
        XCTAssertTrue(try store.save(chat))
        let account = chat.id.uuidString
        let service = "Smart Translate Saved Chats"
        let snapshot = try XCTUnwrap(Vault.loadRevisioned(SavedChat.self, account: account, service: service))
        let updated = try store.append(id: chat.id, speaker: .them, text: "Friday instead?", language: .en)
        XCTAssertThrowsError(try store.remove(unchanged: chat))
        XCTAssertFalse(try Vault.removeRevisioned(account: account, service: service, revision: snapshot.revision))
        XCTAssertEqual(try store.load(id: chat.id), updated)
        try store.remove(unchanged: updated)
        XCTAssertNil(try store.load(id: chat.id))
        XCTAssertThrowsError(try store.remove(unchanged: updated))
        XCTAssertTrue(try store.save(chat))
        XCTAssertFalse(try Vault.removeRevisioned(account: account, service: service, revision: snapshot.revision))
        XCTAssertEqual(try store.load(id: chat.id), chat)
    }

    @MainActor func testRememberCannotFollowAChangedSavedChat() async throws {
        let chat = SavedChat(name:"Mira")
        let store = SavedChatStore.keychain
        defer { try? store.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        let changed = try store.append(id:chat.id,speaker:.them,text:"new",language:.en)
        f.state.rememberWording()
        XCTAssertEqual(try store.load(id:chat.id),changed)
        XCTAssertFalse(f.state.canRemember)
        XCTAssertNil(f.state.remembered)
    }

    @MainActor func testRememberYieldsToNewScreenshotBeforeTimer() async throws {
        let chat = SavedChat(name:"Mira")
        let shot = ChatCapture(title:"Other",lines:[.init(speaker:.them,text:"See you later?")])
        defer { try? SavedChatStore.keychain.remove(id:chat.id); _ = try? ChatCaptureInbox.consume(shot) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        try ChatCaptureInbox.publish(shot)
        f.state.rememberWording()
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
        XCTAssertFalse(f.state.canRemember)
        XCTAssertNil(f.state.remembered)
        XCTAssertEqual(f.state.waitingCapture,shot)
    }

    @MainActor func testRememberUndoSurvivesTypingAndLeavesNewerExamplesIntact() async throws {
        let chat = SavedChat(name:"Mira")
        let store = SavedChatStore.keychain
        defer { try? store.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        f.state.rememberWording()
        f.state.type(" later")
        XCTAssertNotNil(f.state.remembered)
        let newer = SavedChat.Wording(id:UUID(),text:"example added separately")
        try store.remember(newer,in:chat.id)
        XCTAssertThrowsError(try store.rememberEdit(.init(id:UUID(),text:"stale"),in:chat))
        f.state.forgetRemembered()
        XCTAssertEqual(try store.load(id:chat.id)?.wording,[newer])
        XCTAssertNil(f.state.preferredChat)
        XCTAssertNil(f.state.remembered)
        XCTAssertTrue(f.host.proxy.field.text.hasSuffix(" later"))
    }

    @MainActor func testRememberRejectsADraftChangedBeforeTheTap() async throws {
        let chat = SavedChat(name:"Mira")
        defer { try? SavedChatStore.keychain.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        f.host.proxy.field.text = "replacement by the host"
        f.state.rememberWording()
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
        XCTAssertFalse(f.state.canRemember)
    }

    @MainActor func testHostReplacementCannotBecomeRememberedAfterAnotherKey() async throws {
        for notified in [true, false] {
            let mira = recentPerson()
            defer { try? SavedChatStore.keychain.remove(id:mira.id) }
            let f = try await editedSuggestion(for:mira)
            defer { f.close() }
            let count = f.requests.count
            let replacement = "unrelated text from the next conversation"
            f.host.proxy.field.text = replacement
            if notified { f.state.sync() }
            f.state.type("!")
            XCTAssertEqual(f.host.proxy.field.text,replacement + "!")
            XCTAssertFalse(f.state.canRemember)
            f.state.rememberWording()
            XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id),mira)
            XCTAssertNil(f.state.preferredChat)
            XCTAssertEqual(f.requests.count,count)
        }
    }

    @MainActor func testAnotherDraftInSameDocumentCannotInheritTranslation() async throws {
        for event in ["callback","no callback","empty between"] {
            let f = try await startSpanishChat()
            defer { f.close() }
            let count = f.requests.count
            f.state.type("Can we meet tomorrow?")
            if event == "empty between" {
                f.host.proxy.field.text = ""
                f.state.sync()
            }
            f.host.proxy.field.text = "I have an appointment with my doctor tomorrow"
            if event != "no callback" { f.state.sync() }
            f.state.type("!")
            try await Task.sleep(for:.milliseconds(800))
            XCTAssertEqual(f.requests.count,count,event)
            XCTAssertTrue(f.state.outgoing.source.isEmpty,event)
            XCTAssertNil(f.state.latestIncoming,event)
            XCTAssertTrue(f.state.hasEditableDraft,event)
        }
    }

    @MainActor func testBufferedInputStopsWhenTheHostSwapsDraftsDuringReplay() async throws {
        for connected in [true,false] {
            let f = try HighlightFixture()
            defer { f.close() }
            let proxy = f.host.proxy
            f.host.access = connected
            for key in "teh" { f.state.type(String(key)) }
            proxy.nextInsertion = { text in
                proxy.field.insertText(text)
                proxy.nextInsertion = { _ in
                    proxy.field.text = "another conversation"
                }
            }
            f.state.type(" ")
            XCTAssertTrue(f.state.correctingWord)
            for key in "private" { f.state.type(String(key)) }
            try await f.settle { !f.state.editing }
            XCTAssertEqual(proxy.field.text, "another conversation")
            f.state.type("!")
            XCTAssertEqual(proxy.field.text, "another conversation!")
            XCTAssertTrue(f.requests.isEmpty)
        }
    }

    @MainActor func testBufferedInputWaitsForDelayedCorrection() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let proxy = f.host.proxy
        for key in "teh" { f.state.type(String(key)) }
        proxy.nextInsertion = { text in
            Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(12))
                proxy.field.insertText(text)
            }
        }
        f.state.type(" ")
        XCTAssertTrue(f.state.correctingWord)
        for key in "book" { f.state.type(String(key)) }
        try await f.settle { !f.state.editing }
        XCTAssertEqual(proxy.field.text, "the book")
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testHostReplacementInsideKeyCannotBecomeAnAutomaticPreview() async throws {
        for event in ["insert", "delete", "correction"] {
            let f = try await startSpanishChat()
            defer { f.close() }
            let count = f.requests.count
            let proxy = f.host.proxy
            let replacement = "My appointment is with the other doctor tomorrow"
            f.state.type("Can we meet ")
            switch event {
            case "insert":
                proxy.nextInsertion = { text in proxy.field.text = replacement + text }
                f.state.type("!")
            case "delete":
                proxy.afterFirstDeletion = { proxy.field.text = replacement }
                f.state.deleteCharacter()
            default:
                for key in "teh" { f.state.type(String(key)) }
                proxy.nextInsertion = { _ in proxy.field.text = replacement }
                f.state.type(" ")
                XCTAssertTrue(f.state.correctingWord)
                f.state.type("z")
                try await f.settle { !f.state.editing }
            }
            try await Task.sleep(for:.milliseconds(800))
            XCTAssertEqual(proxy.field.text, event == "insert" ? replacement + "!" : replacement,event)
            XCTAssertTrue(f.state.outgoing.source.isEmpty,event)
            XCTAssertNil(f.state.latestIncoming,event)
            XCTAssertEqual(f.requests.count,count,event)
        }
    }

    @MainActor func testHostReplacementInsideKeyCannotBecomeAnExampleOrEdit() async throws {
        let mira = recentPerson()
        defer { try? SavedChatStore.keychain.remove(id:mira.id); try? LocalMetrics.setEnabled(false) }
        let f = try HighlightFixture()
        defer { f.close() }
        try LocalMetrics.setEnabled(true)
        try LocalMetrics.reset()
        try SavedChatStore.keychain.save(mira)
        f.state.openReply()
        f.state.loadSavedChats()
        f.state.reply(to:"Coffee tomorrow?", savedChat:mira.id)
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.chooseReply(suggestion.reply,captureID:nil)
        try await f.settle { !f.state.editing && (try? LocalMetrics.load()?.inserted) == 1 }
        let proxy = f.host.proxy
        proxy.nextInsertion = { text in
            proxy.field.text = "somebody else's draft" + text
            f.state.sync()
        }
        f.state.type("!")
        XCTAssertFalse(f.state.canRemember)
        f.state.rememberWording()
        try await Task.sleep(for:.milliseconds(100))
        XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id),mira)
        XCTAssertEqual(try LocalMetrics.load()?.edited,0)
        XCTAssertFalse(f.state.hasUndo)
    }

    @MainActor func testCursorAndSynchronousHostCallbacksPreserveTypingContext() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let count = f.requests.count
        let proxy = f.host.proxy
        let draft = "Can we meet tomorrow"
        proxy.nextInsertion = { text in
            proxy.field.insertText(text)
            f.state.sync()
        }
        f.state.type(draft)
        proxy.field.selectedRange = NSRange(location:2,length:0)
        f.state.sync()
        proxy.field.selectedRange = NSRange(location:draft.utf16.count,length:0)
        f.state.sync()
        f.state.type("?")
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.requests.count,count + 1)
        XCTAssertEqual(f.state.outgoing.source,draft + "?")
        XCTAssertEqual(f.state.outgoing.direction?.to,.es)
    }

    @MainActor func testCursorOnlyMoveKeepsDeliberateWordingEdit() async throws {
        let mira = recentPerson()
        defer { try? SavedChatStore.keychain.remove(id:mira.id) }
        let f = try await editedSuggestion(for:mira)
        defer { f.close() }
        let field = f.host.proxy.field
        field.selectedRange = NSRange(location:2,length:0)
        f.state.sync()
        field.selectedRange = NSRange(location:field.text.utf16.count,length:0)
        f.state.sync()
        f.state.type(" later")
        XCTAssertTrue(f.state.canRemember)
        f.state.rememberWording()
        XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id)?.wording?.last?.text,field.text)
        f.state.forgetRemembered()
        XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id),mira)
    }

    @MainActor func testUndoRejectsReplacementAfterConversationHandoff() async throws {
        for event in ["share", "copy", "manual", "processed", "expired", "deferred", "during deletion"] {
            let f = try HighlightFixture()
            let shot = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"Coffee later?")])
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            let proxy = f.host.proxy
            f.state.type("private draft for the first person")
            f.state.pasteAndSuggest("Coffee at five?")
            try await f.settle { f.state.chat.coaching != nil }
            let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.applyInline(choice,captureID:nil)
            f.state.confirmPlacement(id:try XCTUnwrap(f.state.placement).id,replace:true)
            try await f.settle { !f.state.editing }
            XCTAssertTrue(f.state.hasUndo)
            switch event {
            case "share": try ChatCaptureInbox.publish(shot)
            case "manual": f.state.pasteAndSuggest("How is your day?")
            case "processed":
                f.board.string = "New topic"
                f.state.openClipboardIfEnabled()
            case "expired": XCTAssertTrue(f.state.expireContext(now:Date().addingTimeInterval(301)))
            case "deferred":
                f.state.undo()
                f.board.string = "New topic"
            case "during deletion": proxy.afterFirstDeletion = { f.board.string = "New topic" }
            default: f.board.string = "New topic"
            }
            if event != "deferred" { f.state.undo() }
            try await f.settle { !f.state.editing }
            XCTAssertEqual(proxy.field.text,choice.reply,event)
            XCTAssertFalse(f.state.hasUndo,event)
            if event == "share" { XCTAssertEqual(try ChatCaptureInbox.latest(),shot) }
        }
    }

    @MainActor func testRememberIgnoresTextSuppliedByHostWithoutAKeyEdit() async throws {
        let chat = SavedChat(name:"Mira")
        defer { try? SavedChatStore.keychain.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        f.host.proxy.field.text = "replacement by the host"
        f.state.sync()
        XCTAssertFalse(f.state.canRemember)
        f.state.rememberWording()
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
    }

    @MainActor func testRememberYieldsToAutomaticCopyWithoutReadingIt() async throws {
        let chat = SavedChat(name:"Mira")
        defer { try? SavedChatStore.keychain.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        f.board.string = "New context"
        f.state.rememberWording()
        XCTAssertFalse(f.state.canRemember)
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
        var pending = false
        f.state.openClipboardIfEnabled { _ in pending = true; return nil }
        XCTAssertTrue(pending)
    }

    @MainActor func testRememberExplainsRejectedExampleAndRecoversAfterCorrection() async throws {
        let chat = SavedChat(name:"Mira")
        defer { try? SavedChatStore.keychain.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        f.state.type(" 1234")
        f.state.rememberWording()
        XCTAssertNotNil(f.state.wordingError)
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
        f.state.deleteCharacter()
        XCTAssertNil(f.state.wordingError)
        f.state.rememberWording()
        XCTAssertNotNil(f.state.remembered)
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id)?.wording?.count,1)
    }

    @MainActor func testRememberNeverSavesFromProtectedField() async throws {
        let chat = SavedChat(name:"Mira")
        defer { try? SavedChatStore.keychain.remove(id:chat.id) }
        let f = try await editedSuggestion(for:chat)
        defer { f.close() }
        f.host.proxy.isSecureTextEntry = true
        f.state.rememberWording()
        XCTAssertEqual(try SavedChatStore.keychain.load(id:chat.id),chat)
        XCTAssertFalse(f.state.canRemember)
    }

    @MainActor func testReplyTapNeverMergesWithAnExistingDraft() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let draft = "not sure yet"
        f.state.type(draft)
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(suggestion, captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text, draft)
        XCTAssertFalse(f.state.hasUndo)
        XCTAssertTrue(f.state.reviewing)
        XCTAssertTrue(f.requests.allSatisfy { !$0.contains(draft) })
    }

    @MainActor func testOnlyVisibleInsertionCounts() async throws {
        for outcome in ["ignored", "clipped", "switched", "delayed", "accepted"] {
            let f = try HighlightFixture()
            defer { f.close(); try? LocalMetrics.setEnabled(false) }
            try LocalMetrics.setEnabled(true)
            try LocalMetrics.reset()
            f.state.pasteAndSuggest("Coffee at five?")
            try await f.settle { f.state.chat.coaching != nil }
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            let proxy = f.host.proxy
            proxy.nextInsertion = { value in
                switch outcome {
                case "ignored": break
                case "clipped": proxy.field.insertText(String(value.prefix(4)))
                case "switched":
                    proxy.documentIdentifier = UUID()
                    proxy.field.text = "other draft"
                case "delayed":
                    Task { @MainActor in
                        try? await Task.sleep(for:.milliseconds(15))
                        proxy.field.insertText(value)
                    }
                default: proxy.field.insertText(value)
                }
            }
            f.state.applyInline(suggestion,captureID:nil)
            try await f.settle { !f.state.editing }
            XCTAssertNil(proxy.nextInsertion)
            let accepted = outcome == "accepted" || outcome == "delayed"
            if accepted {
                try await f.settle { (try? LocalMetrics.load()?.inserted) == 1 }
                XCTAssertEqual(proxy.field.text,suggestion.reply,outcome)
            } else {
                try await Task.sleep(for:.milliseconds(100))
                XCTAssertEqual(proxy.field.text,outcome == "switched" ? "other draft" :
                    outcome == "clipped" ? String(suggestion.reply.prefix(4)) : "",outcome)
            }
            XCTAssertEqual(f.state.hasUndo,accepted,outcome)
            XCTAssertEqual(try LocalMetrics.load()?.inserted,accepted ? 1 : 0,outcome)
            XCTAssertEqual(f.requests.count,1,outcome)
        }
    }

    @MainActor func testOnlyVisibleKeyboardEditsCount() async throws {
        for event in ["ignored", "switched", "external edit", "cursor", "access", "secure", "delete", "accepted"] {
            let f = try HighlightFixture()
            defer { f.close(); try? LocalMetrics.setEnabled(false) }
            try LocalMetrics.setEnabled(true)
            try LocalMetrics.reset()
            f.state.pasteAndSuggest("Coffee at five?")
            try await f.settle { f.state.chat.coaching != nil }
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            let proxy = f.host.proxy
            f.state.applyInline(suggestion,captureID:nil)
            try await f.settle { !f.state.editing && (try? LocalMetrics.load()?.inserted) == 1 }
            switch event {
            case "ignored": proxy.nextInsertion = { _ in }
            case "switched": proxy.nextInsertion = { _ in proxy.documentIdentifier = UUID(); proxy.field.text = "other" }
            case "external edit": proxy.field.text = "other " + suggestion.reply
            case "cursor": proxy.nextInsertion = { _ in proxy.field.selectedTextRange = proxy.field.textRange(from:proxy.field.beginningOfDocument,to:proxy.field.beginningOfDocument) }
            case "access": f.host.access = false
            case "secure": proxy.isSecureTextEntry = true
            default: break
            }
            if event == "delete" { f.state.deleteCharacter() }
            else { f.state.type("!") }
            let accepted = event == "delete" || event == "accepted"
            if accepted { try await f.settle { (try? LocalMetrics.load()?.edited) == 1 } }
            else { try await Task.sleep(for:.milliseconds(100)) }
            XCTAssertEqual(try LocalMetrics.load()?.edited,accepted ? 1 : 0,event)
            XCTAssertEqual(try LocalMetrics.load()?.inserted,1,event)
            if event == "ignored" {
                XCTAssertTrue(f.state.hasUndo)
                f.state.type("?")
                try await f.settle { (try? LocalMetrics.load()?.edited) == 1 }
            }
        }
    }

    @MainActor func testUnconfirmedUndoCannotReviveOnLaterTyping() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.pasteAndSuggest("Coffee at five?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.host.proxy.nextInsertion = { _ in }
        f.state.applyInline(suggestion,captureID:nil)
        try await f.settle { !f.state.editing }
        f.state.type(suggestion.reply)
        XCTAssertFalse(f.state.hasUndo)
        f.state.undo()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,suggestion.reply)
    }

    @MainActor func testRefusedReplacementKeepsOriginalAvailable() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let draft = "my words 👩🏽‍💻"
        f.state.type(draft)
        f.state.pasteAndSuggest("Coffee at five?")
        try await f.settle { f.state.chat.coaching != nil }
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(choice,captureID:nil)
        f.host.proxy.nextInsertion = { _ in }
        f.state.confirmPlacement(id:try XCTUnwrap(f.state.placement).id,replace:true)
        try await f.settle { !f.state.editing }
        XCTAssertFalse(f.state.hasUndo)
        let issue = try XCTUnwrap(f.state.insertionIssue)
        XCTAssertTrue(issue.canRestore)
        f.state.restoreDraft(issue.id)
        try await f.settle { !f.state.editing }
        XCTAssertNil(f.state.insertionIssue)
        XCTAssertEqual(f.host.proxy.field.text,draft)
    }

    @MainActor func testRecoveryIsBoundToOneUnchangedField() async throws {
        for event in ["document", "moved back", "secure", "copy", "share", "late write", "typing", "deferred", "access", "dismissed"] {
            let f = try HighlightFixture()
            let shot = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"Coffee later?")])
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            let proxy = f.host.proxy
            f.state.type("keep this")
            f.state.pasteAndSuggest("Coffee at five?")
            try await f.settle { f.state.chat.coaching != nil }
            let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.applyInline(choice,captureID:nil)
            proxy.nextInsertion = { _ in }
            f.state.confirmPlacement(id:try XCTUnwrap(f.state.placement).id,replace:true)
            try await f.settle { !f.state.editing }
            let issue = try XCTUnwrap(f.state.insertionIssue)
            XCTAssertTrue(issue.canRestore)
            switch event {
            case "document": proxy.documentIdentifier = UUID()
            case "moved back":
                proxy.field.text = "something"
                f.state.sync()
                proxy.field.text = ""
            case "secure": proxy.isSecureTextEntry = true
            case "access": f.host.access = false
            case "share": try ChatCaptureInbox.publish(shot)
            case "copy": f.board.string = "New topic"
            case "late write": proxy.field.text = choice.reply
            case "typing": f.state.type("a")
            case "dismissed": f.state.dismissInsertionIssue()
            default:
                f.state.restoreDraft(issue.id)
                proxy.documentIdentifier = UUID()
            }
            f.state.restoreDraft(issue.id)
            try await f.settle { !f.state.editing }
            XCTAssertEqual(proxy.field.text, event == "typing" ? "a" : event == "late write" ? choice.reply : "",event)
            XCTAssertNil(f.state.insertionIssue,event)
            XCTAssertEqual(f.requests.count,1,event)
        }
    }

    @MainActor func testUndoRejectedWriteCanRestoreWithoutDeletingAgain() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let draft = "my words 👩🏽‍💻"
        f.state.type(draft)
        f.state.pasteAndSuggest("Coffee at five?")
        try await f.settle { f.state.chat.coaching != nil }
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(choice,captureID:nil)
        f.state.confirmPlacement(id:try XCTUnwrap(f.state.placement).id,replace:true)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,choice.reply)
        f.host.proxy.nextInsertion = { _ in }
        f.state.undo()
        try await f.settle { !f.state.editing }
        let issue = try XCTUnwrap(f.state.insertionIssue)
        XCTAssertFalse(f.state.hasUndo)
        XCTAssertTrue(issue.canRestore)
        f.host.proxy.nextInsertion = { _ in }
        f.state.restoreDraft(issue.id)
        try await f.settle { !f.state.editing }
        let retry = try XCTUnwrap(f.state.insertionIssue)
        XCTAssertNotEqual(issue.id,retry.id)
        f.state.restoreDraft(issue.id)
        XCTAssertFalse(f.state.editing)
        XCTAssertEqual(f.host.proxy.field.text,"")
        f.state.restoreDraft(retry.id)
        f.state.restoreDraft(retry.id)
        try await f.settle { !f.state.editing }
        XCTAssertNil(f.state.insertionIssue)
        XCTAssertEqual(f.host.proxy.field.text,draft)
        XCTAssertEqual(f.requests.count,1)
    }

    @MainActor func testLateOrBlockedUndoLeavesOtherFieldsAlone() async throws {
        for event in ["secure", "new document", "lost access"] {
            let f = try HighlightFixture()
            defer { f.close() }
            f.state.pasteAndSuggest("Coffee at five?")
            try await f.settle { f.state.chat.coaching != nil }
            let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.applyInline(choice,captureID:nil)
            try await f.settle { !f.state.editing }
            XCTAssertTrue(f.state.hasUndo)
            if event == "secure" { f.host.proxy.isSecureTextEntry = true }
            if event == "new document" { f.host.proxy.documentIdentifier = UUID() }
            if event == "lost access" { f.host.access = false }
            f.state.undo()
            try await f.settle { !f.state.editing }
            XCTAssertEqual(f.host.proxy.field.text,choice.reply,event)
            XCTAssertFalse(f.state.hasUndo,event)
        }
    }

    @MainActor func testPlacementEditsExcludeDraftAndSyntheticSpaces() async throws {
        let owner = try Vault.captureContext()
        let old = try EditMemory.load()
        defer {
            _ = try? EditMemory.update(owner: owner) { $0 = old }
            try? LocalMetrics.setEnabled(false)
        }
        try LocalMetrics.setEnabled(true)
        for suffix in ["", "tail"] {
            try LocalMetrics.reset()
            try EditMemory.update(owner: owner) { $0 = EditMemory(); $0.setEnabled(true) }
            let f = try HighlightFixture()
            defer { f.close() }
            let prefix = "other text 🪴"
            let field = f.host.proxy.field
            field.text = prefix + suffix
            field.selectedRange = NSRange(location: prefix.utf16.count, length: 0)
            f.state.sync()
            f.state.pasteAndSuggest("Are you free tomorrow?")
            try await f.settle { f.state.chat.coaching != nil }
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.applyInline(suggestion, captureID: nil)
            let placement = try XCTUnwrap(f.state.placement)
            f.state.confirmPlacement(id: placement.id, replace: false)
            try await f.settle { !f.state.editing && f.state.hasUndo }
            let leading = prefix + " " + suggestion.reply
            let trailing = suffix.isEmpty ? "" : " " + suffix
            XCTAssertEqual(field.text, leading + trailing)
            field.selectedRange = NSRange(location: leading.utf16.count, length: 0)
            f.state.sync()
            f.state.type("!")
            XCTAssertEqual(field.text, leading + "!" + trailing)
            field.text = ""
            f.state.sync()
            try await f.settle { (try? EditMemory.load().pairs.count) == 1 }
            let pair = try XCTUnwrap(EditMemory.load().pairs.first)
            XCTAssertEqual(pair.before, suggestion.reply)
            XCTAssertEqual(pair.after, suggestion.reply + "!")
            XCTAssertEqual(pair.source, .reply)
            // The insertion and the edit are counted by separate queues.
            try await f.settle {
                guard let counts = try? LocalMetrics.load() else { return false }
                return counts.smallEdits == 1 && counts.inserted == 1
            }
        }
    }

    @MainActor func testAddingReplyAndUndoPreserveDraftAndCountOnlyConfirmation() async throws {
        let f = try HighlightFixture()
        defer { f.close(); try? LocalMetrics.setEnabled(false) }
        try LocalMetrics.setEnabled(true)
        try LocalMetrics.reset()
        let draft = "not sure yet"
        f.state.type(draft)
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(suggestion, captureID:nil)
        let first = try XCTUnwrap(f.state.placement)
        f.state.cancelPlacement()
        XCTAssertNil(f.state.placement)
        f.state.chooseReply(suggestion.reply, captureID:nil)
        let review = try XCTUnwrap(f.state.placement)
        XCTAssertNotEqual(first.id, review.id)
        f.state.confirmPlacement(id:first.id, replace:true)
        XCTAssertEqual(f.host.proxy.field.text, draft)
        XCTAssertEqual(try LocalMetrics.load()?.inserted,0)
        f.state.confirmPlacement(id:review.id, replace:false)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text, draft + " " + suggestion.reply)
        // Editing can finish before the opt-in Keychain write on the utility task.
        try await f.settle { (try? LocalMetrics.load()?.inserted) == 1 }
        XCTAssertEqual(try LocalMetrics.load()?.inserted,1)
        XCTAssertFalse(f.state.canRemember)
        f.state.undo()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text, draft)
        XCTAssertEqual(f.requests.count,1)
    }

    @MainActor func testExpandedMeaningReplacesOnlyShownLineAndUndoRestoresEmoji() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let prefix = "private earlier paragraph\n"
        let line = "maybe tomorrow 👩🏽‍💻"
        f.state.type(prefix + line)
        f.state.openReply()
        f.state.reply(to:"Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        XCTAssertFalse(suggestion.meaning.isEmpty)
        f.state.chooseReply(suggestion.meaning, captureID:nil)
        let review = try XCTUnwrap(f.state.placement)
        XCTAssertTrue(review.canReplace)
        XCTAssertEqual(review.field.source,line)
        f.state.confirmPlacement(id:review.id, replace:true)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,prefix + suggestion.meaning)
        f.state.undo()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,prefix + line)
        XCTAssertTrue(f.requests.allSatisfy { !$0.contains("private earlier paragraph") && !$0.contains("maybe tomorrow") })
    }

    @MainActor func testMidDraftAllowsOnlyInsertionAndChecksCursor() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let field = f.host.proxy.field
        field.text = "before after"
        field.selectedRange = NSRange(location:6,length:0)
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(suggestion,captureID:nil)
        let review = try XCTUnwrap(f.state.placement)
        XCTAssertFalse(review.canReplace)
        f.state.confirmPlacement(id:review.id, replace:true)
        XCTAssertEqual(field.text,"before after")
        f.state.confirmPlacement(id:review.id, replace:false)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(field.text,"before " + suggestion.reply + " after")
        f.state.undo()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(field.text,"before after")
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        f.state.applyInline(suggestion,captureID:nil)
        let stale = try XCTUnwrap(f.state.placement)
        field.selectedRange = NSRange(location:2,length:0)
        f.state.confirmPlacement(id:stale.id, replace:false)
        XCTAssertNil(f.state.placement)
        XCTAssertEqual(field.text,"before after")
    }

    @MainActor func testChangingDraftDuringReplyReviewCancelsPendingResult() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.openReply()
        f.state.reply(to:"Can you meet tomorrow?")
        XCTAssertTrue(f.state.chat.thinking)
        f.host.proxy.field.text = "Different conversation"
        f.state.sync()
        XCTAssertFalse(f.state.reviewing)
        XCTAssertFalse(f.state.chat.thinking)
        XCTAssertNil(f.state.replyAnchorText)
        try await Task.sleep(for:.milliseconds(150))
        XCTAssertNil(f.state.chat.coaching)
        XCTAssertEqual(f.host.proxy.field.text,"Different conversation")
    }

    @MainActor func testExpandedReplyCannotReturnAfterDraftChangesAndClears() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let old = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.openReply()
        XCTAssertTrue(f.state.reviewing)
        f.host.proxy.field.text = "New chat"
        f.state.sync()
        f.host.proxy.field.text = ""
        f.state.sync()
        f.state.chooseReply(old.reply, captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertTrue(f.host.proxy.field.text.isEmpty)
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertFalse(f.state.incoming.finished)
        XCTAssertNil(f.state.chat.coaching)
    }

    @MainActor func testDelayedPasteCannotSubmitForAChangedReviewField() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.openReply()
        f.host.proxy.field.text = "Later draft"
        f.state.reply(to:"Can you meet tomorrow?")
        XCTAssertFalse(f.state.reviewing)
        XCTAssertFalse(f.state.chat.thinking)
        try await Task.sleep(for:.milliseconds(150))
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertEqual(f.host.proxy.field.text,"Later draft")
    }

    @MainActor func testPasteBelongsToOneFieldAndOneOpeningOfReview() throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let toolbar = f.state.pasteRevision
        XCTAssertTrue(f.state.acceptsPaste(toolbar))
        f.host.proxy.field.text = "123"
        XCTAssertFalse(f.state.acceptsPaste(toolbar))
        let replacement = f.state.pasteRevision
        XCTAssertTrue(f.state.acceptsPaste(replacement))
        f.state.openReply()
        let panel = f.state.pasteRevision
        XCTAssertFalse(f.state.acceptsPaste(replacement))
        XCTAssertTrue(f.state.acceptsPaste(panel))
        f.state.backToKeys()
        f.state.openReply()
        XCTAssertFalse(f.state.acceptsPaste(panel))
        XCTAssertTrue(f.state.acceptsPaste(f.state.pasteRevision))
        f.host.proxy.isSecureTextEntry = true
        XCTAssertFalse(f.state.acceptsPaste(f.state.pasteRevision))
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor private func matchedScreen(_ f: HighlightFixture, automatic: Bool = true) throws -> (SavedChat,ChatCapture) {
        let store = SavedChatStore.keychain
        var prefs = try Vault.load()
        prefs.automaticScreenshotsSince = Date()
        try Vault.save(prefs)
        var mira = SavedChat(name:"Mira")
        mira.add(.me,"Only the west entrance is open",language:.en)
        mira.add(.them,"Still around this afternoon?",language:.en)
        mira.add(.me,"I finish work at five",language:.en)
        try store.save(mira)
        let shot = ChatCapture(title:mira.name,lines:[
            .init(speaker:.them,text:"Still around this afternoon?"),
            .init(speaker:.me,text:"I finish work at five"),
            .init(speaker:.them,text:"Coffee by the station?")
        ],clearSharedScreen:automatic)
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        return (mira,shot)
    }

    @MainActor func testRecheckAfterUsingHistoryOnceRequiresANewChoice() async throws {
        let f = try HighlightFixture()
        let (mira,shot) = try matchedScreen(f)
        defer { try? SavedChatStore.keychain.remove(id:mira.id); f.close() }
        let offer = try XCTUnwrap(f.state.historyOffer)
        f.state.useOfferedHistory(id:offer.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.captureHistoryName,mira.name)
        XCTAssertTrue(f.requests.first?.contains("west entrance") == true)
        f.state.openReply()
        let token = try XCTUnwrap(f.state.recheckID)
        f.state.recheckScreenshot(id:token)
        let reopened = try XCTUnwrap(f.state.captureReview)
        XCTAssertEqual(reopened.lines,shot.lines)
        XCTAssertEqual(reopened.capturedAt,shot.capturedAt)
        XCTAssertFalse(reopened.canSuggestAutomatically)
        XCTAssertNil(f.state.captureAttachment)
        XCTAssertNil(f.state.captureHistoryName)
        XCTAssertNil(f.state.preferredChat)
        XCTAssertNil(f.state.historyOffer)
        XCTAssertNil(f.state.chat.replyContext)
        let last = try XCTUnwrap(reopened.lines.last)
        XCTAssertTrue(f.state.editLine(in:reopened,lineID:last.id,text:"Coffee by the library?"))
        XCTAssertEqual(f.requests.count,1)
        f.state.replyToCapture(id:shot.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count,2)
        XCTAssertTrue(f.requests[1].contains("Coffee by the library?"))
        XCTAssertFalse(f.requests[1].contains("west entrance"))
        XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id),mira)
        XCTAssertTrue(f.host.proxy.field.text.isEmpty)
    }

    @MainActor func testConcurrentKeepLeavesScreenshotAvailableWithoutSharing() async throws {
        let f = try HighlightFixture()
        let shot = ChatCapture(title:"Mira",lines:[
            .init(speaker:.unknown,text:"Private appointment"),
            .init(speaker:.them,text:"Coffee at five?")
        ])
        defer {
            if let pending = try? ChatCaptureInbox.latest() { _ = try? ChatCaptureInbox.consume(pending) }
            try? SavedChatStore.keychain.remove(id:shot.id)
            f.close()
        }
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        f.state.loadSavedChats()
        // The companion keeps a different edit between showing the toggle and tapping it.
        var existing = SavedChat(id:shot.id,name:"Mira",thread:ChatThread())
        existing.add(.them,"Only in the saved copy",language:.en)
        XCTAssertTrue(try SavedChatStore.keychain.save(existing))
        f.state.replyToCapture(id:shot.id,keep:true)
        XCTAssertFalse(f.state.chat.thinking)
        XCTAssertTrue(f.requests.isEmpty)
        let review = try XCTUnwrap(f.state.captureReview)
        XCTAssertEqual(try ChatCaptureInbox.latest(),review)
        XCTAssertEqual(review.lines.map(\.text),["Coffee at five?"])
        XCTAssertEqual(review.capturedAt,shot.capturedAt)
        XCTAssertFalse(review.canSuggestAutomatically)
        XCTAssertTrue(f.state.savedChats.contains(existing))
        XCTAssertNil(f.state.captureAttachment)
        XCTAssertNotNil(f.state.captureNotice)
        f.state.replyToCapture(id:review.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count,1)
        XCTAssertTrue(f.requests[0].contains("Coffee at five?"))
        XCTAssertFalse(f.requests[0].contains("Only in the saved copy"))
        XCTAssertFalse(f.requests[0].contains("Private appointment"))
        XCTAssertEqual(try SavedChatStore.keychain.load(id:shot.id),existing)
        XCTAssertTrue(f.host.proxy.field.text.isEmpty)
    }

    @MainActor func testMatchedHistoryKeepsEveryKeyInPlace() async throws {
        let f = try HighlightFixture()
        let (mira,_) = try matchedScreen(f)
        defer { try? SavedChatStore.keychain.remove(id:mira.id); f.close() }
        let offer = try XCTUnwrap(f.state.historyOffer)
        try checkKeyboard(f.state)
        f.state.useOfferedHistory(id:offer.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertTrue(f.state.showsInlineReplies)
        try checkKeyboard(f.state)
    }

    @MainActor func testMatchedHistoryNeedsOneExplicitTapAndNeverKeepsNewLines() async throws {
        let f = try HighlightFixture()
        let (mira,shot) = try matchedScreen(f)
        defer { try? SavedChatStore.keychain.remove(id:mira.id); f.close() }
        let offer = try XCTUnwrap(f.state.historyOffer)
        XCTAssertEqual(offer.name,mira.name)
        XCTAssertNil(f.state.preferredChat)
        XCTAssertNil(f.state.captureAttachment)
        XCTAssertNil(f.state.chat.replyContext)
        XCTAssertTrue(f.requests.isEmpty)
        f.state.useOfferedHistory(id:offer.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.captureHistoryName,mira.name)
        XCTAssertEqual(f.state.replyAnchorText,shot.lines.last?.text)
        XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text),
                       ["Only the west entrance is open"] + shot.lines.map(\.text))
        XCTAssertNil(f.state.historyOffer)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertEqual(try SavedChatStore.keychain.load(id:mira.id),mira)
        XCTAssertTrue(f.host.proxy.field.text.isEmpty)
        f.state.useOfferedHistory(id:offer.id)
        XCTAssertEqual(f.requests.count,1)
        XCTAssertTrue(f.requests[0].contains("Only the west entrance is open"))
    }

    @MainActor func testMatchedScreenReviewCanStillUseOnlyTheScreenshot() async throws {
        let f = try HighlightFixture()
        let (mira,shot) = try matchedScreen(f)
        defer { try? SavedChatStore.keychain.remove(id:mira.id); f.close() }
        let offer = try XCTUnwrap(f.state.historyOffer)
        f.state.openCaptureReview()
        XCTAssertNil(f.state.historyOffer)
        f.state.useOfferedHistory(id:offer.id)
        XCTAssertTrue(f.requests.isEmpty)
        f.state.replyToCapture(id:shot.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertNil(f.state.captureHistoryName)
        XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text),shot.lines.map(\.text))
        XCTAssertFalse(f.requests.contains { $0.contains("west entrance") })
    }

    @MainActor func testStaleHistoryOfferNeverUsesAnotherScreenFieldOrSavedRevision() throws {
        for event in ["name","saved","screen","copy","field","draft","access","settings","secure","timeout"] {
            let f = try HighlightFixture()
            let store = SavedChatStore.keychain
            let (mira,shot) = try matchedScreen(f)
            let duplicate = SavedChat(name:"MIRA")
            defer {
                try? store.remove(id:mira.id)
                try? store.remove(id:duplicate.id)
                if let pending = try? ChatCaptureInbox.latest() { _ = try? ChatCaptureInbox.consume(pending) }
                f.close()
            }
            let offer = try XCTUnwrap(f.state.historyOffer,event)
            var expected = shot
            switch event {
            case "name": try store.save(duplicate)
            case "saved": _ = try store.append(id:mira.id,speaker:.me,text:"Changed",language:.en)
            case "screen":
                expected = ChatCapture(title:"Other",lines:[.init(speaker:.them,text:"Try tomorrow?")])
                try ChatCaptureInbox.publish(expected)
            case "copy": f.board.string = "New copy"
            case "field": f.host.proxy.documentIdentifier = UUID()
            case "draft":
                f.host.proxy.field.text = "draft"
                f.state.sync()
                f.host.proxy.field.text = ""
            case "access": f.host.access = false
            case "settings":
                var prefs = try Vault.load()
                prefs.automaticScreenshotsSince = nil
                try Vault.save(prefs)
            case "timeout": _ = f.state.expireContext(now:Date().addingTimeInterval(301))
            default: f.host.proxy.isSecureTextEntry = true
            }
            f.state.useOfferedHistory(id:offer.id)
            XCTAssertNil(f.state.historyOffer,event)
            XCTAssertNil(f.state.captureAttachment,event)
            XCTAssertNil(f.state.chat.replyContext,event)
            XCTAssertFalse(f.state.chat.thinking,event)
            XCTAssertEqual(try ChatCaptureInbox.latest(),expected,event)
            XCTAssertTrue(f.requests.isEmpty,event)
        }
    }

    @MainActor func testLateHostAndTimerCallbacksCannotProcessAfterDismissal() async throws {
        let f = try HighlightFixture()
        var settings = try Vault.load()
        settings.automaticScreenshotsSince = Date()
        try Vault.save(settings)
        let shot = ChatCapture(title:"Ari",lines:[
            .init(speaker:.me,text:"I finish work at five"),
            .init(speaker:.them,text:"Coffee by the station?")],clearSharedScreen:true)
        defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
        f.state.disappear()
        try ChatCaptureInbox.publish(shot)
        f.board.string = "New private copy"
        f.state.refreshPreferences()
        f.state.refreshCapture(force:true)
        f.state.openClipboardIfEnabled { _ in
            XCTFail("Dismissed keyboard read the clipboard")
            return nil
        }
        try await Task.sleep(for:.milliseconds(100))
        XCTAssertFalse(f.state.preferences.suggestsRepliesAutomatically)
        XCTAssertNil(f.state.waitingCapture)
        XCTAssertNil(f.state.captureReply)
        XCTAssertNil(f.state.chat.replyContext)
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertEqual(try ChatCaptureInbox.latest(),shot)
        f.state.appear()
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count,1)
        XCTAssertFalse(try XCTUnwrap(f.requests.first).contains("New private copy"))
    }

    @MainActor func testTurningOffAutomaticScreenshotsHidesTheOfferBeforeAnyTap() throws {
        let f = try HighlightFixture()
        let (mira,shot) = try matchedScreen(f)
        defer {
            _ = try? ChatCaptureInbox.consume(shot)
            try? SavedChatStore.keychain.remove(id:mira.id)
            f.close()
        }
        XCTAssertNotNil(f.state.historyOffer)
        var settings = try Vault.load()
        settings.automaticScreenshotsSince = nil
        try Vault.save(settings)
        f.state.refreshCapture(force:true)
        XCTAssertNil(f.state.historyOffer)
        XCTAssertEqual(f.state.waitingCapture,shot)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testManualOrOccupiedScreensNeverOfferOneTapHistory() throws {
        for event in ["manual","occupied","duplicate","protected"] {
            let f = try HighlightFixture()
            let duplicate = SavedChat(name:"mira")
            if event == "occupied" { f.host.proxy.field.text = "draft" }
            if event == "duplicate" { try SavedChatStore.keychain.save(duplicate) }
            if event == "protected" { f.host.proxy.isSecureTextEntry = true }
            let (mira,shot) = try matchedScreen(f,automatic:event != "manual")
            defer {
                try? SavedChatStore.keychain.remove(id:mira.id)
                try? SavedChatStore.keychain.remove(id:duplicate.id)
                _ = try? ChatCaptureInbox.consume(shot)
                f.close()
            }
            XCTAssertNil(f.state.historyOffer,event)
            XCTAssertEqual(f.state.waitingCapture,shot,event)
            XCTAssertNil(f.state.chat.replyContext,event)
        }
    }

    @MainActor private func expandedScreenshot(_ f: HighlightFixture, keep: Bool = false) async throws -> ChatCapture {
        let shot = ChatCapture(title:"Example", lines:[
            .init(speaker:.unknown,text:"Private appointment"),
            .init(speaker:.me,text:"I finish work at three"),
            .init(speaker:.them,text:"Coffee at five?")
        ])
        try ChatCaptureInbox.publish(shot)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        f.state.replyToCapture(id:shot.id, keep:keep)
        try await f.settle { f.state.chat.coaching != nil }
        f.state.openReply()
        XCTAssertTrue(f.state.reviewing)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertEqual(f.state.captureReply?.lines, [])
        return shot
    }

    @MainActor func testRecheckOnlyRestoresIncludedLinesAndWaitsForAnotherTap() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.type("keep this")
        let shot = try await expandedScreenshot(f)
        let token = try XCTUnwrap(f.state.recheckID)
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        let count = f.requests.count
        f.state.recheckScreenshot(id:token)
        let restored = try XCTUnwrap(f.state.captureReview)
        XCTAssertEqual(restored, try ChatCaptureInbox.latest())
        XCTAssertEqual(restored.lines, Array(shot.lines.dropFirst()))
        XCTAssertEqual(restored.capturedAt,shot.capturedAt)
        XCTAssertEqual(restored.id,shot.id)
        XCTAssertFalse(restored.canSuggestAutomatically)
        XCTAssertNil(f.state.recheckID)
        XCTAssertNil(f.state.chat.coaching)
        f.state.applyInline(suggestion,captureID:shot.id)
        XCTAssertNil(f.state.placement)
        let last = try XCTUnwrap(restored.lines.last)
        XCTAssertTrue(f.state.editLine(in:restored,lineID:last.id,text:"Coffee at seven?"))
        XCTAssertEqual(f.requests.count,count)
        f.state.replyToCapture(id:restored.id)
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.replyAnchorText,"Coffee at seven?")
        XCTAssertTrue(f.requests.dropFirst(count).contains { $0.contains("Coffee at seven?") })
        XCTAssertFalse(f.requests.contains { $0.contains("Private appointment") })
        f.state.openReply()
        let next = try XCTUnwrap(f.state.recheckID)
        XCTAssertNotEqual(next,token)
        f.state.recheckScreenshot(id:token)
        XCTAssertNil(try ChatCaptureInbox.latest())
        f.state.recheckScreenshot(id:next)
        f.state.discardCapture(id:shot.id)
        f.state.recheckScreenshot(id:next)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertEqual(f.host.proxy.field.text,"keep this")
    }

    @MainActor func testManualScreenshotRecheckIgnoresUnrelatedClipboard() async throws {
        let f = try HighlightFixture()
        defer {
            if let pending = try? ChatCaptureInbox.latest() { _ = try? ChatCaptureInbox.consume(pending) }
            f.close()
        }
        var prefs = try Vault.load()
        prefs.setAutomaticReplies(false,pasteboardVersion:f.board.changeCount)
        try Vault.save(prefs)
        let shot = try await expandedScreenshot(f)
        let token = try XCTUnwrap(f.state.recheckID)
        f.board.string = "An unrelated copy"
        f.state.recheckScreenshot(id:token)
        XCTAssertEqual(f.state.captureReview?.id,shot.id)
        XCTAssertEqual(f.requests.count,1)
        XCTAssertFalse(f.requests[0].contains("An unrelated copy"))
    }

    @MainActor func testNewCopyBeatsScreenshotRecheckWithoutBeingConsumed() async throws {
        let f = try HighlightFixture()
        defer {
            if let pending = try? ChatCaptureInbox.latest() { _ = try? ChatCaptureInbox.consume(pending) }
            f.close()
        }
        _ = try await expandedScreenshot(f)
        let token = try XCTUnwrap(f.state.recheckID)
        let count = f.requests.count
        f.board.string = "Can we meet by the library tomorrow?"
        f.state.recheckScreenshot(id:token)
        XCTAssertNil(f.state.recheckID)
        XCTAssertNil(f.state.captureReview)
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertFalse(f.state.reviewing)
        XCTAssertEqual(f.requests.count,count)
        f.state.openClipboardIfEnabled()
        try await f.settle { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.replyAnchorText,"Can we meet by the library tomorrow?")
        XCTAssertEqual(f.requests.count,count + 1)
        XCTAssertTrue(f.requests.last?.contains("by the library tomorrow") == true)
        XCTAssertFalse(f.requests.last?.contains("Coffee at five") == true)
    }

    @MainActor func testRecheckYieldsToNewShareEvenAfterItWasConsumed() async throws {
        for consumed in [false,true] {
            let f = try HighlightFixture()
            defer { f.close() }
            _ = try await expandedScreenshot(f)
            let token = try XCTUnwrap(f.state.recheckID)
            let newer = ChatCapture(title:nil,lines:[.init(speaker:.them,text:"Meet at the station?")])
            defer { _ = try? ChatCaptureInbox.consume(newer) }
            try ChatCaptureInbox.publish(newer)
            if consumed { XCTAssertTrue(try ChatCaptureInbox.consume(newer)) }
            f.state.recheckScreenshot(id:token)
            XCTAssertNil(f.state.captureReview)
            XCTAssertNil(f.state.recheckID)
            XCTAssertEqual(try ChatCaptureInbox.latest(),consumed ? nil : newer)
            XCTAssertEqual(f.state.waitingCapture,consumed ? nil : newer)
        }
    }

    @MainActor func testRecheckClearsWithFieldAccessOrSession() async throws {
        for change in ["field","access","timeout","secure"] {
            let f = try HighlightFixture()
            defer { f.close() }
            _ = try await expandedScreenshot(f)
            let token = try XCTUnwrap(f.state.recheckID)
            switch change {
            case "field": f.host.proxy.documentIdentifier = UUID()
            case "access": f.host.access = false
            case "timeout": XCTAssertTrue(f.state.expireContext(now:Date().addingTimeInterval(301)))
            default: f.host.proxy.isSecureTextEntry = true
            }
            f.state.recheckScreenshot(id:token)
            XCTAssertNil(f.state.recheckID,change)
            XCTAssertNil(try ChatCaptureInbox.latest(),change)
        }
    }

    @MainActor func testKeptScreenshotDoesNotOfferTemporaryRecheck() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let shot = try await expandedScreenshot(f,keep:true)
        defer { try? SavedChatStore.keychain.remove(id:shot.id) }
        XCTAssertNil(f.state.recheckID)
        XCTAssertNotNil(try SavedChatStore.keychain.load(id:shot.id))
    }

    @MainActor func testScreenshotSupersedesCopyAroundPastePrompt() async throws {
        for timing in ["before read", "during read", "denied", "timer during read"] {
            let f = try HighlightFixture()
            let shot = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"Coffee by the station?")])
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            f.board.string = "Older copied message"
            if timing == "before read" { try ChatCaptureInbox.publish(shot) }
            var reads = 0
            f.state.openClipboardIfEnabled { board in
                reads += 1
                if timing != "before read" {
                    do { try ChatCaptureInbox.publish(shot) }
                    catch { XCTFail("Could not stage screenshot") }
                }
                if timing == "timer during read" { f.state.refreshCapture(force:true) }
                return timing == "denied" ? nil : board.string
            }
            XCTAssertEqual(reads,timing == "before read" ? 0 : 1,timing)
            XCTAssertEqual(f.state.waitingCapture,shot,timing)
            XCTAssertNil(f.state.chat.replyContext,timing)
            try await Task.sleep(for:.milliseconds(80))
            XCTAssertTrue(f.requests.isEmpty,timing)
            _ = try ChatCaptureInbox.consume(shot)
            f.state.refreshCapture(force:true)
            f.state.openClipboardIfEnabled { _ in
                XCTFail("The older copy came back after the screenshot was dismissed")
                return nil
            }
        }
    }

    @MainActor func testAutomaticScreenshotConsumedDuringPasteStillTakesPriority() async throws {
        for poll in [false,true] {
            let f = try HighlightFixture()
            var settings = try Vault.load()
            settings.automaticScreenshotsSince = Date()
            try Vault.save(settings)
            let shot = ChatCapture(title:"Ari",lines:[
                .init(speaker:.me,text:"I finish work at five"),
                .init(speaker:.them,text:"Coffee by the station?")],clearSharedScreen:true)
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            f.board.string = "Older copied message"
            f.state.openClipboardIfEnabled { board in
                do { try ChatCaptureInbox.publish(shot) }
                catch { XCTFail("Could not stage screenshot") }
                if poll { f.state.refreshCapture(force:true) }
                return board.string
            }
            try await f.settle { f.state.chat.coaching != nil }
            XCTAssertEqual(f.state.captureReply?.id,shot.id)
            XCTAssertNil(try ChatCaptureInbox.latest())
            XCTAssertEqual(f.requests.count,1)
            let request = try XCTUnwrap(f.requests.first)
            XCTAssertTrue(request.contains("Coffee by the station?"))
            XCTAssertFalse(request.contains("Older copied message"))
        }
    }

    @MainActor func testPendingPasteYieldsToScreenshotBeforePoll() throws {
        let f = try HighlightFixture()
        let share = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"Coffee at five?")])
        defer { _ = try? ChatCaptureInbox.consume(share); f.close() }
        f.state.openReply()
        let pending = f.state.pasteRevision
        try ChatCaptureInbox.publish(share)
        XCTAssertFalse(f.state.acceptsPaste(pending))
        XCTAssertEqual(f.state.waitingCapture,share)
        XCTAssertFalse(f.state.reviewing)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testLosingFullAccessHidesPendingScreenshotAndSavedNames() throws {
        let f = try HighlightFixture()
        let share = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"Coffee at five?")])
        defer { _ = try? ChatCaptureInbox.consume(share); f.close() }
        try ChatCaptureInbox.publish(share)
        f.state.refreshCapture(force:true)
        f.state.openCaptureReview()
        XCTAssertEqual(f.state.captureReview,share)
        let saved = SavedChat(name:"Example")
        defer { try? SavedChatStore.keychain.remove(id:saved.id) }
        try SavedChatStore.keychain.save(saved)
        f.state.loadSavedChats()
        XCTAssertTrue(f.state.savedChats.contains { $0.id == saved.id })
        f.host.access = false
        f.state.refreshCapture()
        XCTAssertNil(f.state.captureReview)
        XCTAssertNil(f.state.waitingCapture)
        XCTAssertTrue(f.state.savedChats.isEmpty)
        XCTAssertFalse(f.state.reviewing)
        f.host.access = true
        f.state.refreshCapture(force:true)
        XCTAssertEqual(f.state.waitingCapture,share)
        XCTAssertNil(f.state.captureReview)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testNewScreenshotInvalidatesPendingReplyPlacement() async throws {
        let f = try HighlightFixture()
        let share = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"Coffee at five?")])
        defer { _ = try? ChatCaptureInbox.consume(share); f.close() }
        f.state.type("keep this")
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(suggestion,captureID:nil)
        let stale = try XCTUnwrap(f.state.placement)
        try ChatCaptureInbox.publish(share)
        f.state.confirmPlacement(id:stale.id, replace:true)
        XCTAssertEqual(f.state.waitingCapture,share)
        XCTAssertNil(f.state.placement)
        XCTAssertEqual(f.host.proxy.field.text,"keep this")
    }

    @MainActor func testFreshSharePreventsStaleOneTapInsertionBeforeNextPoll() async throws {
        let f = try HighlightFixture()
        let share = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"Coffee at five?")])
        defer { _ = try? ChatCaptureInbox.consume(share); f.close() }
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        try ChatCaptureInbox.publish(share)
        f.state.applyInline(suggestion,captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.state.waitingCapture,share)
        XCTAssertNil(f.state.placement)
        XCTAssertTrue(f.host.proxy.field.text.isEmpty)
    }

    @MainActor func testProtectedFieldClearsPlacement() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.type("keep this")
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.settle { f.state.chat.coaching != nil }
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(suggestion,captureID:nil)
        let stale = try XCTUnwrap(f.state.placement)
        f.host.proxy.isSecureTextEntry = true
        f.state.confirmPlacement(id:stale.id, replace:true)
        XCTAssertNil(f.state.placement)
        XCTAssertEqual(f.host.proxy.field.text,"keep this")
    }

    @MainActor func testRapidDraftOnlyPreviewsFinalTextAndClearsOnEdit() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let count = f.requests.count
        let draft = "Can we meet tomorrow?"
        for key in draft { f.state.type(String(key)) }
        XCTAssertEqual(f.requests.count,count)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.requests.count,count + 1)
        XCTAssertEqual(f.state.outgoing.source,draft)
        XCTAssertEqual(f.state.outgoing.direction?.to,.es)
        XCTAssertEqual(f.host.proxy.field.text,draft)
        f.state.deleteCharacter()
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
        XCTAssertFalse(f.state.outgoing.finished)
        f.host.proxy.documentIdentifier = UUID()
        try await Task.sleep(for:.milliseconds(750))
        XCTAssertEqual(f.requests.count,count + 1)
        XCTAssertEqual(f.host.proxy.field.text,String(draft.dropLast()))
    }

    @MainActor func testRevokingAutomaticRepliesStopsPendingDraft() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let count = f.requests.count
        f.state.type("Can we meet tomorrow?")
        var prefs = try Vault.load()
        prefs.setAutomaticReplies(false, pasteboardVersion:f.board.changeCount)
        try Vault.save(prefs)
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count, count)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
    }

    @MainActor func testNewShareSupersedesPendingDraft() async throws {
        let f = try await startSpanishChat()
        let item = ChatCapture(title:"Example", lines:[.init(speaker:.them,text:"Coffee at five?")])
        defer { _ = try? ChatCaptureInbox.consume(item); f.close() }
        let count = f.requests.count
        f.state.type("Can we meet tomorrow?")
        try ChatCaptureInbox.publish(item)
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count, count)
        XCTAssertEqual(f.state.waitingCapture, item)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
    }

    @MainActor func testNewCopyStopsEarlierReplyActionsBeforeClipboardPoll() async throws {
        for action in ["insert","expanded","guidance","refine","between tap and insertion","placement","screenshot"] {
            let f = try HighlightFixture()
            defer { f.close() }
            let draft = action == "placement" ? "My existing draft" : ""
            if !draft.isEmpty { f.state.type(draft) }
            var screenID: UUID?
            if action == "screenshot" {
                screenID = try await expandedScreenshot(f).id
            } else {
                f.state.pasteAndSuggest("Coffee at five?")
                try await f.settle { f.state.chat.coaching != nil }
            }
            let old = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            let count = f.requests.count
            if ["expanded","refine"].contains(action) { f.state.openReply() }
            if ["placement","between tap and insertion"].contains(action) {
                f.state.applyInline(old,captureID:nil)
            }
            let placement = f.state.placement
            let newer = "Please stop contacting me."
            f.board.string = newer
            switch action {
            case "insert": f.state.applyInline(old,captureID:nil)
            case "expanded","screenshot": f.state.chooseReply(old.reply,captureID:screenID)
            case "guidance": f.state.requestGuidance()
            case "refine": f.state.refineReply("ask about the park")
            case "placement": f.state.confirmPlacement(id:try XCTUnwrap(placement).id,replace:true)
            default: break
            }
            try await f.settle { !f.state.editing && !f.state.chat.thinking }
            XCTAssertEqual(f.host.proxy.field.text,draft,action)
            XCTAssertFalse(f.state.reviewing,action)
            XCTAssertNil(f.state.chat.coaching,action)
            XCTAssertNil(f.state.replyAnchorText,action)
            XCTAssertNil(f.state.latestIncoming,action)
            XCTAssertEqual(f.requests.count,count,action)
            // Resolving an old tap must not read or consume the newer copy.
            f.state.openClipboardIfEnabled()
            XCTAssertEqual(f.state.latestIncoming,newer,action)
            XCTAssertEqual(f.requests.count,count,action)
            XCTAssertEqual(f.host.proxy.field.text,draft,action)
        }
    }

    @MainActor func testManualRepliesIgnoreUnrelatedClipboardChanges() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        var settings = try Vault.load()
        settings.setAutomaticReplies(false,pasteboardVersion:f.board.changeCount)
        try Vault.save(settings)
        f.state.refreshPreferences()
        f.state.pasteAndSuggest("Coffee at five?")
        try await f.settle { f.state.chat.coaching != nil }
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.board.string = "Something else"
        f.state.applyInline(choice,captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,choice.reply)
    }

    @MainActor func testInterruptionBetweenTapAndReplacementPreservesDraft() async throws {
        for event in ["share","copy","protected","access","cancel"] {
            let f = try HighlightFixture()
            let shot = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"Coffee later?")])
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            let original = "keep my words"
            f.state.type(original)
            f.state.pasteAndSuggest("Are you free tomorrow?")
            try await f.settle { f.state.chat.coaching != nil }
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.applyInline(suggestion,captureID:nil)
            let choice = try XCTUnwrap(f.state.placement)
            f.state.confirmPlacement(id:choice.id,replace:true)
            XCTAssertTrue(f.state.editing)
            switch event {
            case "share": try ChatCaptureInbox.publish(shot)
            case "copy": f.board.string = "New topic"
            case "protected": f.host.proxy.isSecureTextEntry = true
            case "access": f.host.access = false
            default: f.state.dismissSuggestions()
            }
            try await f.settle { !f.state.editing }
            XCTAssertEqual(f.host.proxy.field.text,original,event)
            XCTAssertFalse(f.state.hasUndo,event)
            XCTAssertNil(f.state.chat.coaching,event)
            if event == "share" {
                XCTAssertEqual(f.state.waitingCapture,shot)
                XCTAssertEqual(try ChatCaptureInbox.latest(),shot)
            }
        }
    }

    @MainActor func testInterruptionDuringDeletionRestoresOnlyTheOriginalField() async throws {
        for event in ["copy","share","cancel","other field","same field, new text"] {
            let f = try HighlightFixture()
            let shot = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"Coffee later?")])
            defer { _ = try? ChatCaptureInbox.consume(shot); f.close() }
            let original = "keep my words"
            f.state.type(original)
            f.state.pasteAndSuggest("Coffee tomorrow?")
            try await f.settle { f.state.chat.coaching != nil }
            let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
            f.state.applyInline(suggestion,captureID:nil)
            let choice = try XCTUnwrap(f.state.placement)
            let proxy = f.host.proxy
            proxy.afterFirstDeletion = {
                switch event {
                case "copy": f.board.string = "New topic"
                case "share":
                    do { try ChatCaptureInbox.publish(shot) }
                    catch { XCTFail("Could not stage screenshot") }
                case "cancel": f.state.dismissSuggestions()
                case "other field":
                    proxy.documentIdentifier = UUID()
                    proxy.field.text = "other draft"
                default: proxy.field.text = "other draft"
                }
            }
            f.state.confirmPlacement(id:choice.id,replace:true)
            try await f.settle { !f.state.editing }
            XCTAssertNil(proxy.afterFirstDeletion)
            let switched = event == "other field" || event == "same field, new text"
            XCTAssertEqual(proxy.field.text,switched ? "other draft" : original,event)
            XCTAssertFalse(f.state.hasUndo,event)
            if event == "share" { XCTAssertEqual(f.state.waitingCapture,shot) }
        }
    }

    @MainActor func testNewCopyDoesNotChangeTheSelectedMessage() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.select("¿Estás libre mañana?")
        let item = try XCTUnwrap(f.state.highlight)
        f.state.answerHighlight(item)
        try await f.settle { f.state.chat.coaching != nil }
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.board.string = "A separate message"
        f.state.applyInline(choice,captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,"before " + choice.reply + " after")
    }

    @MainActor func testNewCopyStopsAnAutomaticDraftPreviewFromReplacingText() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let original = "Can we meet tomorrow?"
        f.state.type(original)
        try await f.settle { f.state.outgoing.finished }
        f.board.string = "Are you still working?"
        f.state.useDraftTranslation()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,original)
        XCTAssertFalse(f.state.outgoing.finished)
        XCTAssertFalse(f.state.hasUndo)
    }

    @MainActor func testNewCopySupersedesPendingDraftBeforeNextPoll() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let count = f.requests.count
        f.state.type("Can we meet tomorrow?")
        f.board.string = "Coffee at five?"
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count, count)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
        f.state.openClipboardIfEnabled()
        XCTAssertEqual(f.state.latestIncoming, "Coffee at five?")
        XCTAssertEqual(f.host.proxy.field.text, "Can we meet tomorrow?")
    }

    @MainActor func testHostTextChangeDoesNotAuthorizeDraft() async throws {
        let f = try await startSpanishChat()
        defer { f.close() }
        let count = f.requests.count
        f.host.proxy.insertText("Can we meet tomorrow?")
        f.state.sync()
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count, count)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
        f.state.type("!")
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count, count)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
        f.state.prepareDraft(polish:false,to:.es)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.requests.count,count + 1)
        XCTAssertEqual(f.state.outgoing.source,"Can we meet tomorrow?!")
    }

    @MainActor func testRestoreAfterPolishOnlyRejectsCopiesNewerThanTheTap() async throws {
        for newer in [true,false] {
            let f = try HighlightFixture()
            defer { f.close() }
            let draft = "um can we can we meet?"
            f.state.type(draft)
            f.state.prepareDraft(polish:true)
            try await f.settle { f.state.outgoing.finished }
            f.board.string = "Already copied while reviewing"
            f.host.proxy.nextInsertion = { _ in }
            f.state.useDraftTranslation()
            try await f.settle { !f.state.editing }
            let issue = try XCTUnwrap(f.state.insertionIssue)
            if newer { f.board.string = "Something else" }
            f.state.restoreDraft(issue.id)
            try await f.settle { !f.state.editing }
            XCTAssertEqual(f.host.proxy.field.text,newer ? "" : draft)
            XCTAssertNil(f.state.insertionIssue)
            XCTAssertEqual(f.requests.count,1)
            var pending = false
            f.state.openClipboardIfEnabled { _ in pending = true; return nil }
            XCTAssertTrue(pending)
        }
    }

    @MainActor func testSwitchingIntoAnExistingDraftPolishesOnlyTheLastLine() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.disappear()
        let field = f.host.proxy.field
        let first = "Private earlier paragraph\n"
        let text = first + "um can we can we meet?"
        field.text = text
        XCTAssertEqual(field.text, text)
        field.selectedTextRange = field.textRange(from:field.endOfDocument,to:field.endOfDocument)
        f.state.appear()
        XCTAssertTrue(f.state.hasEditableDraft)
        XCTAssertNil(f.state.highlight)
        try await Task.sleep(for:.milliseconds(750))
        XCTAssertTrue(f.requests.isEmpty)
        f.state.prepareDraft(polish:true)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.requests.count,1)
        XCTAssertTrue(f.requests[0].contains("um can we can we meet?"))
        XCTAssertFalse(f.requests[0].contains("Private earlier paragraph"))
        XCTAssertEqual(field.text,text)
        f.board.string = "New copy mid-review"
        f.state.openClipboardIfEnabled { _ in XCTFail("Copy interrupted review"); return nil }
        XCTAssertTrue(f.state.manualDraftPreview)
        f.state.useDraftTranslation()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(field.text,first + "can we meet?")
        XCTAssertFalse(f.state.manualDraftPreview)
        XCTAssertFalse(f.state.outgoing.finished)
        f.state.undo()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(field.text,text)
        XCTAssertEqual(f.requests.count,1)
    }

    @MainActor func testDraftTranslationInTapOnlyModeAndStaleOrSpecialField() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        var prefs = try Vault.load()
        prefs.setAutomaticReplies(false,pasteboardVersion:f.board.changeCount)
        try Vault.save(prefs)
        f.state.refreshPreferences()
        f.state.type("Can we meet tomorrow?")
        XCTAssertTrue(f.state.hasEditableDraft)
        f.state.prepareDraft(polish:false)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.state.outgoing.direction?.to,.es)
        f.state.cancelHighlightPreview()
        f.state.prepareDraft(polish:false,to:.fr)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.state.outgoing.direction?.to,.fr)
        f.host.proxy.field.text = "other field"
        f.state.useDraftTranslation()
        f.state.prepareDraft(polish:true)
        XCTAssertEqual(f.host.proxy.field.text,"other field")
        f.host.proxy.keyboardType = .URL
        f.state.sync()
        XCTAssertFalse(f.state.hasEditableDraft)
        f.state.prepareDraft(polish:true)
        XCTAssertFalse(f.state.outgoing.finished)
        f.host.proxy.keyboardType = .default
        f.host.proxy.field.text = "verification code 112233"
        f.host.proxy.field.selectedTextRange = f.host.proxy.field.textRange(from:f.host.proxy.field.endOfDocument,to:f.host.proxy.field.endOfDocument)
        f.state.sync()
        f.state.prepareDraft(polish:false)
        XCTAssertNotNil(f.state.outgoing.error)
        XCTAssertEqual(f.requests.count,2)
    }

    @MainActor func testCursorMovementAndUndoNeverSubmitDraft() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.type("Can we meet tomorrow?")
        f.board.string = "¿Estás libre mañana?"
        f.state.openClipboardIfEnabled()
        try await f.settle { f.state.incoming.finished }
        let field = f.host.proxy.field
        field.selectedTextRange = field.textRange(from:field.beginningOfDocument,to:field.beginningOfDocument)
        f.state.sync()
        XCTAssertFalse(f.state.hasEditableDraft)
        field.selectedTextRange = field.textRange(from:field.endOfDocument,to:field.endOfDocument)
        f.state.sync()
        try await Task.sleep(for:.milliseconds(750))
        XCTAssertEqual(f.requests.count,1)
        f.state.prepareDraft(polish:false)
        try await f.settle { f.state.outgoing.finished }
        f.state.useDraftTranslation()
        try await f.settle { !f.state.editing }
        f.state.undo()
        try await f.settle { !f.state.editing }
        try await Task.sleep(for:.milliseconds(750))
        XCTAssertEqual(f.requests.count,2)
        XCTAssertEqual(field.text,"Can we meet tomorrow?")
    }

    @MainActor func testPartialSelectionRequiresTapAndReplacesOnlySelectionWithUndo() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        let original = "Can we meet tomorrow?"
        f.select(original)
        let item = try XCTUnwrap(f.state.highlight)
        XCTAssertEqual(item.target,.es)
        f.state.prepareHighlight(item)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.requests.count,1)
        XCTAssertFalse(f.requests[0].contains("before Can we"))
        XCTAssertEqual(f.host.proxy.selectedText,original)
        f.state.useDraftTranslation()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,"before Quedamos mañana? after")
        f.state.undo()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,"before \(original) after")
    }

    @MainActor func testForeignSelectionDebouncesAndOffersBothMeaningAndReplies() async throws {
        let f = try HighlightFixture(automatic:true)
        defer { f.close() }
        f.select("¿Qué hora es?")
        f.select("¿Estás libre mañana?")
        for _ in 0..<4 { f.state.sync() }
        f.board.string = "New copy while selected"
        f.state.openClipboardIfEnabled { _ in XCTFail("Clipboard took over the selection"); return nil }
        try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count,2)
        XCTAssertTrue(f.requests.allSatisfy { !$0.contains("before ¿") && !$0.contains("¿Qué hora") })
        XCTAssertEqual(f.state.incoming.translation,"Are you free tomorrow?")
        XCTAssertEqual(f.host.proxy.selectedText,"¿Estás libre mañana?")
        let first = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(first,captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,"before A qué hora? after")
    }

    @MainActor func testClipboardConsentAloneDoesNotShareSelectedText() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.select("¿Estás libre mañana?")
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertTrue(f.requests.isEmpty)
        f.state.answerHighlight(try XCTUnwrap(f.state.highlight))
        try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
        f.state.openReply()
        f.state.useHighlightedMeaning()
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,"before Are you free tomorrow? after")
    }

    @MainActor func testPolishIsExplicitAndAStalePreviewCannotReplaceANewSelection() async throws {
        let f = try HighlightFixture(automatic:true)
        defer { f.close() }
        f.select("um can we can we meet?")
        let item = try XCTUnwrap(f.state.highlight)
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertTrue(f.requests.isEmpty)
        f.state.prepareHighlight(item,polish:true)
        try await f.settle { f.state.outgoing.finished }
        XCTAssertEqual(f.state.outgoing.translation,"can we meet?")
        f.host.proxy.select("changed")
        f.state.useDraftTranslation()
        f.state.sync()
        f.state.prepareHighlight(item)
        XCTAssertFalse(f.state.outgoing.finished)
        XCTAssertEqual(f.host.proxy.selectedText,"changed")
        XCTAssertEqual(f.requests.count,1)
    }

    @MainActor func testSavedChatCannotAutoTranslateEditsToPracticeDraft() async throws {
        let f = try HighlightFixture()
        var chat = SavedChat(name:"Mira")
        chat.add(.them,"¿Estás libre mañana?",language:.es)
        defer { try? SavedChatStore.keychain.remove(id:chat.id); f.close() }
        try SavedChatStore.keychain.save(chat)

        let sample = KeyboardPracticeSample.plans
        f.board.setItems([["public.utf8-plain-text":sample.message, KeyboardPracticeSample.marker:Data([1])]])
        f.state.pasteAndSuggest(sample.message)
        XCTAssertEqual(f.state.chat.practice,sample)
        let suggestion = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(suggestion,captureID:nil)
        try await f.settle { !f.state.editing }
        XCTAssertEqual(f.host.proxy.field.text,suggestion.reply)
        XCTAssertTrue(f.requests.isEmpty)

        // Explicitly using history authorizes the chat, not the practice text in the field.
        f.state.openReply()
        f.state.loadSavedChats()
        f.state.reply(savedChat:chat.id)
        try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
        f.state.backToKeys()
        let count = f.requests.count
        XCTAssertGreaterThan(count,0)
        f.state.type(" Can we meet tomorrow?")
        XCTAssertFalse(f.state.hasEditableDraft)
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count,count)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
        XCTAssertFalse(f.requests.contains { $0.contains(suggestion.reply) })
    }

    @MainActor func testSelectingAPracticeReplyStaysOffline() async throws {
        let f = try HighlightFixture(automatic:true)
        defer { f.close() }
        let sample = KeyboardPracticeSample.spanish
        f.board.setItems([["public.utf8-plain-text":sample.message, KeyboardPracticeSample.marker:Data([1])]])
        f.state.pasteAndSuggest(sample.message)
        XCTAssertEqual(f.state.chat.practice, sample)
        f.select("¿Estás libre mañana?")
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertNil(f.state.highlight)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testClearingASelectionDoesNotTranslateSurroundingText() async throws {
        let f = try HighlightFixture()
        defer { f.close() }
        f.state.pasteAndSuggest("¿Estás libre mañana?")
        try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
        let count = f.requests.count
        f.select("Can we meet tomorrow?")
        let field = f.host.proxy.field
        field.selectedTextRange = field.textRange(from:field.endOfDocument,to:field.endOfDocument)
        f.state.sync()
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertEqual(f.requests.count,count)
        XCTAssertFalse(f.state.outgoing.finished)
    }

    private let mixedLine = "ma ra7 2e2dar abel l 8, dont wait 3layye"

    @MainActor func testSelectedClosingRequestsStayLocalWithoutAReply() throws {
        let f = try HighlightFixture(automatic:true)
        defer { f.close() }
        for message in ["I want this to end. I don’t want any more texts from you.",
                        "Quiero cerrar esto. Te pido que no vuelvas a escribirme."] {
            f.select(message)
            f.state.answerHighlight(try XCTUnwrap(f.state.highlight))
            f.state.requestGuidance()
            XCTAssertTrue(f.state.showsInlineReplies)
            XCTAssertEqual(f.state.chat.coaching?.replies.count,0)
            XCTAssertFalse(f.state.chat.thinking)
            XCTAssertFalse(f.state.incoming.translating)
            XCTAssertEqual(f.host.proxy.selectedText,message)
            XCTAssertTrue(f.requests.isEmpty)
            f.state.dismissSuggestions()
        }
    }

    @MainActor func testMixedSelectionWaitsForReviewAndTranslatesOnlyTheSelection() async throws {
        for replies in [false,true] {
            let f = try HighlightFixture(automatic:true)
            defer { f.close() }
            f.select(mixedLine)
            let item = try XCTUnwrap(f.state.highlight)
            XCTAssertTrue(item.needsReview)
            XCTAssertEqual(item.target,.en)
            f.state.answerHighlight(item,automatic:true)
            f.state.prepareHighlight(item)
            f.state.answerHighlight(item)
            try await Task.sleep(for:.milliseconds(750))
            XCTAssertTrue(f.requests.isEmpty)
            f.state.reviewSelection(item)
            let review = try XCTUnwrap(f.state.pasteReview)
            XCTAssertEqual(review.text,mixedLine)
            f.state.confirmPaste(id:review.id)
            XCTAssertTrue(f.requests.isEmpty)
            f.state.confirmSelection(review.id,includeReplies:replies)
            f.state.confirmSelection(review.id,includeReplies:replies)
            if replies {
                try await f.settle { f.state.incoming.finished && f.state.chat.coaching != nil }
                XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text),[mixedLine])
                XCTAssertTrue(f.state.showsInlineReplies)
                XCTAssertEqual(f.state.incoming.direction?.to,.en)
            } else {
                try await f.settle { f.state.outgoing.finished }
                XCTAssertEqual(f.state.outgoing.direction?.to,.en)
                XCTAssertNil(f.state.chat.replyContext)
            }
            XCTAssertEqual(f.requests.count,replies ? 2 : 1)
            XCTAssertTrue(f.requests.allSatisfy { $0.contains(mixedLine) && !$0.contains("before ma ra7") && !$0.contains("3layye after") })
            XCTAssertEqual(f.host.proxy.selectedText,mixedLine)
            if replies { f.state.openReply(); f.state.useHighlightedMeaning() }
            else { f.state.useDraftTranslation() }
            try await f.settle { !f.state.editing }
            XCTAssertEqual(f.host.proxy.field.text,"before I can’t make it before 8, don’t wait for me after")
            f.state.undo()
            try await f.settle { !f.state.editing }
            XCTAssertEqual(f.host.proxy.field.text,"before " + mixedLine + " after")
        }
    }

    @MainActor func testMixedSelectionApprovalDoesNotSurviveChanges() throws {
        for event in ["cancel","same again","dismiss","access","protected","other field","stale","new screen"] {
            let f = try HighlightFixture(automatic:true)
            let screen = ChatCapture(title:"Ari",lines:[.init(speaker:.them,text:"Coffee later?")])
            defer { _ = try? ChatCaptureInbox.consume(screen); f.close() }
            f.select(mixedLine)
            let item = try XCTUnwrap(f.state.highlight)
            f.state.reviewSelection(item)
            let review = try XCTUnwrap(f.state.pasteReview)
            switch event {
            case "cancel": f.state.close()
            case "same again":
                f.select("other text")
                f.select(mixedLine)
                f.state.reviewSelection(item)
                XCTAssertNil(f.state.pasteReview)
            case "dismiss": f.state.disappear()
            case "access": f.host.access = false
            case "protected": f.host.proxy.isSecureTextEntry = true
            case "other field": f.host.proxy.documentIdentifier = UUID()
            case "stale": f.host.proxy.select("changed")
            default: try ChatCaptureInbox.publish(screen)
            }
            f.state.confirmSelection(review.id,includeReplies:true)
            XCTAssertNil(f.state.pasteReview,event)
            XCTAssertFalse(f.state.chat.thinking,event)
            XCTAssertFalse(f.state.incoming.translating,event)
            XCTAssertTrue(f.requests.isEmpty,event)
        }
    }

    @MainActor func testMixedSelectionDoesNotUnlockUnknownCodesOrLinks() throws {
        let f = try HighlightFixture(automatic:true)
        defer { f.close() }
        for suffix in [" 123456"," code: ABC123"," 8H5XYZ"," https://example.com","\nZXCDE"," p\u{200B}in:42"] {
            f.select(mixedLine+suffix)
            let item = try XCTUnwrap(f.state.highlight)
            XCTAssertFalse(item.allowed)
            XCTAssertFalse(item.needsReview)
            f.state.reviewSelection(item)
            XCTAssertNil(f.state.pasteReview)
        }
        XCTAssertFalse(ClipboardFilter.allows(mixedLine))
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testFilteredSelectionsAndSecureOrSpecialFieldsStayLocal() async throws {
        let f = try HighlightFixture(automatic:true)
        defer { f.close() }
        f.select("código de seguridad 123456")
        XCTAssertEqual(f.state.highlight?.allowed,false)
        f.host.proxy.isSecureTextEntry = true
        f.select("¿Estás libre mañana?")
        XCTAssertNil(f.state.highlight)
        f.host.proxy.isSecureTextEntry = false
        f.host.proxy.keyboardType = .emailAddress
        f.select("¿Qué hora es?")
        XCTAssertNil(f.state.highlight)
        f.host.proxy.keyboardType = .default
        f.select("¿Vamos al cine mañana?")
        var prefs = try Vault.load()
        prefs.automaticSelections = false
        try Vault.save(prefs)
        try await Task.sleep(for:.milliseconds(800))
        XCTAssertTrue(f.requests.isEmpty)
    }
}
#endif
