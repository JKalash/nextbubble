import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import KeyboardHost

/// A UIKit compose field with a caret at the end. No real keyboard or permissions are changed.
@MainActor private final class ComposeProxy: NSObject, UITextDocumentProxy {
    private let field = UITextField()
    var text: String { field.text ?? "" }
    var documentIdentifier = UUID()
    var documentReady = true
    override func value(forKey key: String) -> Any? {
        if key == "documentIdentifier", !documentReady { return nil }
        return super.value(forKey: key)
    }
    var documentContextBeforeInput: String? { text }
    var documentContextAfterInput: String? { "" }
    var documentInputMode: UITextInputMode? { nil }
    var selectedText: String? { nil }
    var hasText: Bool { !text.isEmpty }
    func insertText(_ text: String) { field.insertText(text) }
    func deleteBackward() { field.deleteBackward() }
    func adjustTextPosition(byCharacterOffset offset: Int) { XCTFail("Unexpected cursor move") }
    func setMarkedText(_ markedText: String, selectedRange: NSRange) { XCTFail("Unexpected marked text") }
    func unmarkText() { XCTFail("Unexpected unmark") }
}

@MainActor private final class Host: UIInputViewController {
    let field = ComposeProxy()
    var access = true
    override var textDocumentProxy: UITextDocumentProxy { field }
    override var hasFullAccess: Bool { access }
    override var needsInputModeSwitchKey: Bool { false }
}

private final class FakeAI: URLProtocol {
    static let lock = NSLock()
    static var requests: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        do {
            let json: Any
            if let body = request.httpBody { json = try JSONSerialization.jsonObject(with: body) }
            else {
                let stream = try XCTUnwrap(request.httpBodyStream)
                stream.open()
                defer { stream.close() }
                json = try JSONSerialization.jsonObject(with: stream)
            }
            let body = try XCTUnwrap(json as? [String: Any])
            let model = try XCTUnwrap(body["model"] as? String)
            Self.lock.withLock { Self.requests.append(model) }
            let data: Data
            if body["stream"] as? Bool == true {
                let messages = try XCTUnwrap(body["messages"] as? [[String: String]])
                let translated = messages.last?["content"] == "I need to check first" ? "Tengo que comprobarlo" : "Are you free tomorrow?"
                data = Data("""
                data: {"choices":[{"delta":{"content":"\(translated)"}}]}

                data: {"choices":[{"delta":{},"finish_reason":"stop"}]}

                """.utf8)
            } else {
                let options = ["¿A qué hora?", "Me gustaría", "No puedo"].map {
                    ["style": "Choice", "reply": $0, "meaning": "Meaning"]
                }
                let answer: [String: Any] = ["read": "An invitation", "next_move": "Check first", "replies": options]
                let value = String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
                data = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": value]]]])
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
}

@MainActor private final class Fixture {
    let host = Host()
    let board = UIPasteboard.withUniqueName()
    let session: URLSession
    let state: KeyboardState
    var requests: [String] { FakeAI.lock.withLock { FakeAI.requests } }

    init(automatic: Bool, connected: Bool = true) throws {
        FakeAI.lock.withLock { FakeAI.requests.removeAll() }
        UserDefaults.standard.removeObject(forKey: "lastAutomaticPasteboardVersion")
        var settings = Preferences()
        settings.apiKey = connected ? "synthetic" : ""
        settings.setAutomaticReplies(automatic, pasteboardVersion: board.changeCount)
        try Vault.save(settings)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeAI.self]
        let session = URLSession(configuration: config)
        self.session = session
        state = KeyboardState(pasteboard: board) { AIClient(settings: $0, session: session, voice: nil) }
        state.owner = host
        state.appear()
    }

    func close() {
        state.disappear()
        session.invalidateAndCancel()
        UIPasteboard.remove(withName: board.name)
    }

    func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(15))
        }
        throw TranslateIssue("Keyboard did not settle. \(state.chat.coachError ?? state.chat.error ?? state.outgoing.error ?? "")")
    }
}

final class KeyboardTests: XCTestCase {
    func testAddressFormsAreExplicitScopedAndSurviveOtherUpdates() throws {
        let store = SavedChatStore.keychain
        let first = SavedChat(name: "Same name")
        let second = SavedChat(name: first.name)
        XCTAssertTrue(try store.save(first))
        defer { try? store.remove(id: first.id) }
        XCTAssertTrue(try store.save(second))
        defer { try? store.remove(id: second.id) }
        XCTAssertNil(try store.load(id: first.id)?.addressForm)
        let selected = try store.setAddressForm(.feminine, in: first)
        XCTAssertEqual(selected.addressForm, .feminine)
        XCTAssertNil(try store.load(id: second.id)?.addressForm)
        XCTAssertThrowsError(try store.setAddressForm(.group, in: first))
        let appended = try store.append(id: first.id, speaker: .them, text: "When?", language: .en)
        XCTAssertEqual(appended.addressForm, .feminine)
        let example = SavedChat.Wording(id: UUID(), text: "after work")
        let remembered = try store.remember(example, in: first.id)
        XCTAssertEqual(remembered.addressForm, .feminine)
        let group = try store.setAddressForm(.group, in: selected)
        XCTAssertEqual(group.addressForm, .group)
        XCTAssertEqual(group.thread, appended.thread)
        XCTAssertEqual(group.wording, [example])
        let cleared = try store.setAddressForm(nil, in: group)
        XCTAssertNil(cleared.addressForm)
        XCTAssertNil(try store.load(id: first.id)?.addressForm)
        XCTAssertEqual(Set(SavedChat.AddressForm.allCases.map(\.instruction)).count, 3)
    }

    @MainActor func testReplyGoalsReuseOneExchangeAndLeaveComposerAlone() async throws {
        let f = try Fixture(automatic: false)
        defer { f.close() }
        let message = "Would you like to meet up tomorrow?"
        f.state.pasteAndSuggest(message)
        try await f.waitFor { f.state.chat.coaching != nil }
        f.state.openReply()
        XCTAssertEqual(ReplyGoal.allCases.count, 4)
        XCTAssertEqual(Set(ReplyGoal.allCases.map(\.direction)).count, 4)
        for goal in ReplyGoal.allCases {
            let previous = f.requests.count
            f.state.refineReply(goal.direction)
            try await f.waitFor { f.state.chat.coaching != nil }
            XCTAssertEqual(f.requests.count, previous + 1)
            XCTAssertEqual(ReplyGoal.selected(by: f.state.chat.replyIntent), goal)
            XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text), [message])
            XCTAssertEqual(f.state.chat.coaching?.replies.count, 3)
            XCTAssertTrue(f.host.field.text.isEmpty)
        }
        f.state.refineReply("I need to check my calendar")
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertNil(ReplyGoal.selected(by: f.state.chat.replyIntent))
        f.state.close()
        XCTAssertNil(f.state.chat.replyIntent)
    }

    @MainActor func testReplyGoalsCannotOverrideStopOrMissingContext() throws {
        let f = try Fixture(automatic: false)
        defer { f.close() }
        for message in ["Please stop texting me", "yeah 😅"] {
            f.state.pasteAndSuggest(message)
            f.state.openReply()
            for goal in ReplyGoal.allCases { f.state.refineReply(goal.direction) }
            XCTAssertNil(f.state.chat.replyIntent)
            XCTAssertFalse(f.state.chat.thinking)
            XCTAssertTrue(f.requests.isEmpty)
        }
    }

    @MainActor func testDismissingKeyboardDuringPasteDoesNotSend() throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.board.string = "Are you free tomorrow?"
        f.state.openClipboardIfEnabled { board in
            f.state.disappear()
            return board.string
        }
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertFalse(f.state.chat.thinking)
        XCTAssertFalse(f.state.preferences.suggestsRepliesAutomatically)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testDeniedReadWaitsForUserPasteAndThenResumes() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        let message = "Are you free tomorrow?"
        f.board.string = message
        f.state.openClipboardIfEnabled { _ in
            f.state.openClipboardIfEnabled { _ in XCTFail("Reentrant read"); return nil }
            return nil
        }
        XCTAssertNotNil(f.state.clipboardNotice)
        f.state.openClipboardIfEnabled { _ in XCTFail("Repeated read"); return nil }
        f.board.string = message
        f.state.openClipboardIfEnabled { _ in XCTFail("Prompt after denial"); return nil }
        XCTAssertTrue(f.requests.isEmpty)
        f.state.pasteAndSuggest(message)
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertNil(f.state.clipboardNotice)
        f.state.openClipboardIfEnabled { _ in XCTFail("Read again after manual paste"); return nil }
        f.board.string = "Are you free tonight?"
        f.state.openClipboardIfEnabled()
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count, 2)
    }

    @MainActor func testCopyRequiresLiveConnectionBeforeRead() throws {
        let f = try Fixture(automatic: true, connected: false)
        defer { f.close() }
        f.board.string = "Are you free tomorrow?"
        f.state.openClipboardIfEnabled { _ in XCTFail("Unnecessary read"); return nil }
        XCTAssertEqual(f.state.clipboardNotice, AIClient.connectionHint)
        XCTAssertNil(f.state.latestIncoming)
    }

    @MainActor func testChangedClipboardOrConsentDuringPromptDiscardsRead() throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.board.string = "Are you free tomorrow?"
        f.state.openClipboardIfEnabled { board in
            let old = board.string
            board.string = "How about tonight?"
            return old
        }
        XCTAssertNil(f.state.latestIncoming)
        var settings = try Vault.load()
        settings.setAutomaticReplies(false, pasteboardVersion: f.board.changeCount)
        f.state.openClipboardIfEnabled { board in
            do { try Vault.save(settings) } catch { XCTFail(error.localizedDescription) }
            return board.string
        }
        XCTAssertFalse(f.state.preferences.suggestsRepliesAutomatically)
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testCopyWaitsForDocumentAndHandlesEachVersionOnce() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.host.field.documentReady = false
        let message = "Are you free tomorrow?"
        f.board.string = message
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.latestIncoming)
        f.host.field.documentReady = true
        f.state.openClipboardIfEnabled()
        try await f.waitFor { f.state.chat.coaching != nil }
        f.state.openClipboardIfEnabled()
        XCTAssertEqual(f.requests.count, 1)

        f.state.type("h")
        f.state.deleteCharacter()
        XCTAssertFalse(f.state.showsInlineReplies)
        f.board.string = message
        f.state.openClipboardIfEnabled()
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests.count, 2)
        f.state.disappear()
        f.state.appear()
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.latestIncoming)
    }

    @MainActor func testCopyAfterAutomaticConsentRevokedWithDraft() throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.state.type("my draft")
        var settings = try Vault.load()
        settings.setAutomaticReplies(false, pasteboardVersion: f.board.changeCount)
        try Vault.save(settings)
        f.board.string = "¿Estás libre mañana?"
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertTrue(f.state.incoming.source.isEmpty)
    }

    @MainActor func testSharedScreenRequiresConsentAndEndsOnThem() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        func share(_ speaker: ChatCapture.Speaker) throws -> ChatCapture {
            let item = ChatCapture(title:"Example", lines:[
                .init(speaker:.me,text:"I finish work at five today"),
                .init(speaker:speaker,text:"Are you free tomorrow?")
            ],clearSharedScreen:true)
            try ChatCaptureInbox.publish(item)
            f.state.refreshCapture(force:true)
            return item
        }
        let first = try share(.them)
        XCTAssertEqual(f.state.waitingCapture,first)
        var prefs = try Vault.load()
        prefs.automaticScreenshotsSince = Date()
        try Vault.save(prefs)
        let mine = try share(.me)
        XCTAssertEqual(f.state.waitingCapture,mine)
        f.state.type("already typing")
        let busy = try share(.them)
        XCTAssertEqual(f.state.waitingCapture,busy)
        XCTAssertTrue(f.requests.isEmpty)
        f.host.field.deleteBackward()
        while f.host.field.hasText { f.host.field.deleteBackward() }
        let clear = try share(.them)
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.captureReply?.id,clear.id)
        XCTAssertEqual(f.state.replyAnchorText,"Are you free tomorrow?")
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertEqual(f.requests,[Preferences.defaultModel])
    }

    @MainActor func testExplicitStopNeedsNoModelOrFollowup() throws {
        let f = try Fixture(automatic:true)
        defer { f.close() }
        for message in ["Please stop messaging me.", "Por favor, no me escribas más."] {
            f.state.pasteAndSuggest(message)
            f.state.requestGuidance()
            XCTAssertTrue(f.state.showsInlineReplies)
            XCTAssertEqual(f.state.chat.coaching?.replies.count,0)
            XCTAssertFalse(f.state.chat.canRetry)
            XCTAssertFalse(f.state.chat.thinking)
            XCTAssertFalse(f.state.incoming.translating)
            XCTAssertTrue(f.requests.isEmpty)
            f.state.dismissSuggestions()
        }
    }

    @MainActor func testCopiedGroupDraftNeverBecomesANewIncomingMessage() throws {
        let f = try Fixture(automatic:true)
        defer { f.close() }
        f.board.setItems([["public.utf8-plain-text":"Can anyone cover Tuesday?",
                           KeyboardPracticeSample.draftMarker:Data([1])]])
        f.state.openClipboardIfEnabled { _ in XCTFail("Read our own outgoing draft"); return nil }
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertNotNil(f.state.clipboardNotice)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testScreenshotContextIsTemporaryUnlessKept() async throws {
        for keep in [false,true] {
            let f = try Fixture(automatic:false)
            defer { f.close() }
            let archive = SavedChatStore.keychain
            var chat = SavedChat(name:"Casey")
            chat.add(.me,"I work until five today",language:.en)
            chat.add(.them,"How about the library steps?",language:.en)
            try archive.save(chat)
            defer { try? archive.remove(id:chat.id) }
            let screen = ChatCapture(title:chat.name,lines:[
                .init(speaker:.me,text:"I work until five today"),
                .init(speaker:.them,text:"How about the library steps?"),
                .init(speaker:.them,text:"Can you meet at seven?")
            ])
            try ChatCaptureInbox.publish(screen)
            f.state.refreshCapture(force:true)
            f.state.openCaptureReview()
            f.state.loadSavedChats()
            XCTAssertTrue(f.state.attachCaptureChat(id:chat.id,to:screen.id))
            f.state.replyToCapture(id:screen.id,archiveID:chat.id,keep:keep)
            try await f.waitFor { f.state.chat.coaching != nil }
            XCTAssertEqual(f.state.chat.replyContext?.turns.map(\.text),screen.lines.map(\.text))
            XCTAssertEqual(f.state.preferredChat?.id,chat.id)
            XCTAssertEqual(try archive.load(id:chat.id)?.thread.turns.count,keep ? 3 : 2)
            if keep {
                XCTAssertTrue(f.state.expireContext(now:Date().addingTimeInterval(301)))
            } else {
                try archive.remove(id:chat.id)
                f.state.requestGuidance()
            }
            XCTAssertNil(f.state.chat.replyContext)
            XCTAssertNil(f.state.preferredChat)
            XCTAssertFalse(f.state.showsInlineReplies)
            XCTAssertEqual(f.requests.count,1)
        }
    }

    @MainActor func testFilteredPasteIsLocalUntilConfirmed() async throws {
        let f = try Fixture(automatic:true)
        defer { f.close() }
        let mixed = "ma ra7 2e2dar abel l 8, dont wait 3layye"
        f.board.string = mixed
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.pasteReview)
        f.state.pasteAndSuggest(mixed)
        let review = try XCTUnwrap(f.state.pasteReview)
        XCTAssertEqual(review.text,mixed)
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertFalse(f.state.chat.thinking)
        XCTAssertFalse(f.state.incoming.translating)
        f.board.string = "New clipboard content"
        f.state.openClipboardIfEnabled { _ in XCTFail("Replaced local review"); return nil }
        f.state.confirmPaste(id:review.id)
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.replyAnchorText,mixed)
        XCTAssertEqual(f.requests,[Preferences.defaultModel])
    }

    @MainActor func testCancelledOrStalePasteCannotBeShared() throws {
        let f = try Fixture(automatic:false)
        defer { f.close() }
        f.state.pasteAndSuggest("Verification code 123456")
        let first = try XCTUnwrap(f.state.pasteReview)
        f.state.backToKeys()
        f.state.confirmPaste(id:first.id)
        XCTAssertNil(f.state.pasteReview)
        f.state.pasteAndSuggest("See example.org today")
        let second = try XCTUnwrap(f.state.pasteReview)
        f.host.field.documentIdentifier = UUID()
        f.state.confirmPaste(id:second.id)
        XCTAssertNil(f.state.pasteReview)
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testPastingForSomeoneUsesHistoryWithoutWritingIt() async throws {
        let f = try Fixture(automatic:false)
        defer { f.close() }
        var chat = SavedChat(name:"Casey")
        chat.add(.me,"Working until five",language:.en)
        let store = SavedChatStore.keychain
        try store.save(chat)
        defer { try? store.remove(id:chat.id) }
        f.state.openReply()
        f.state.loadSavedChats()
        f.state.reply(to:"Can you meet at 6pm?",savedChat:chat.id)
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.savedChatName,chat.name)
        XCTAssertEqual(try store.load(id:chat.id),chat)
        f.state.reply(to:"ra7 2e2dar abel l 8",savedChat:chat.id)
        let pending = try XCTUnwrap(f.state.pasteReview)
        XCTAssertEqual(pending.recipient,chat)
        _ = try store.append(id:chat.id,speaker:.me,text:"Changed",language:.en)
        f.state.confirmPaste(id:pending.id)
        XCTAssertNil(f.state.savedChatName)
        XCTAssertNotNil(f.state.chat.coachError)
        XCTAssertEqual(f.requests.count,1)
    }

    @MainActor func testIsolatedAcknowledgmentWaitsForContext() throws {
        let f = try Fixture(automatic:true)
        defer { f.close() }
        f.state.pasteAndSuggest("yeah")
        XCTAssertEqual(f.state.chat.coachError,KeyboardState.missingQuestion)
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertNil(f.state.preferredChat)
    }

    @MainActor func testAutomaticWaitIncludesPastePermissionOnlyForUsableSuggestions() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close(); try? LocalMetrics.setEnabled(false) }
        try LocalMetrics.setEnabled(true)
        try LocalMetrics.reset()
        f.board.string = "Please stop messaging me"
        f.state.openClipboardIfEnabled()
        XCTAssertTrue(f.requests.isEmpty)
        XCTAssertNil(try LocalMetrics.load()?.automaticTiming)
        f.board.string = "Are you free tomorrow?"
        f.state.openClipboardIfEnabled { board in
            // Stand in for a synchronous permission prompt.
            Thread.sleep(forTimeInterval: 0.55)
            return board.string
        }
        try await f.waitFor { (try? LocalMetrics.load()?.automaticTiming?.count) == 1 }
        let timing = try XCTUnwrap(LocalMetrics.load()?.automaticTiming)
        XCTAssertEqual(timing.buckets.first, 0, "Wait must include the first half-second before the request")
        XCTAssertEqual(timing.count, 1)
    }

    @MainActor func testOptInInsertionAndEditCounters() async throws {
        let f = try Fixture(automatic:false)
        defer { f.close(); try? LocalMetrics.setEnabled(false) }
        try LocalMetrics.setEnabled(true)
        try LocalMetrics.reset()
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.waitFor { f.state.chat.coaching != nil }
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(choice, captureID:nil)
        try await f.waitFor { !f.state.editing }
        f.state.type("!")
        f.state.type("!")
        try await f.waitFor { (try? LocalMetrics.load()?.edited) == 1 }
        let values = try XCTUnwrap(LocalMetrics.load())
        XCTAssertEqual(values.inserted,1)
        XCTAssertEqual(values.replyRequests,1)
        XCTAssertEqual(values.usableReplies,1)
        XCTAssertEqual(values.edited,1)
        XCTAssertNil(values.automaticTiming, "A manual paste has no automatic clipboard observation")
        try LocalMetrics.setEnabled(false)
        XCTAssertNil(try LocalMetrics.load())
    }

    @MainActor func testTapOnlyAndRestrictedTyping() async throws {
        let f = try Fixture(automatic: false)
        defer { f.close() }
        f.board.string = "Are you free tomorrow?"
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertFalse(f.state.showsInlineReplies)
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.waitFor { !f.state.chat.thinking }
        XCTAssertEqual(f.requests, [Preferences.defaultModel])
        f.state.disappear()
        f.host.access = false
        f.state.appear()
        f.state.type("okay!")
        f.state.deleteCharacter()
        XCTAssertEqual(f.host.field.text, "okay")
        f.state.pasteAndSuggest("another message")
        XCTAssertEqual(f.requests.count, 1)
        XCTAssertNil(f.state.chat.coaching)
    }

    @MainActor func testAutomaticCopyGuidanceInsertAndUndo() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.board.string = "OTP: 123456"
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.latestIncoming)
        XCTAssertNotNil(f.state.clipboardNotice)
        f.board.string = "Are you free tomorrow?"
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.clipboardNotice)
        try await f.waitFor { f.state.chat.coaching != nil }
        XCTAssertEqual(f.requests, [Preferences.defaultModel])
        f.state.requestGuidance()
        try await f.waitFor { !f.state.chat.thinking }
        XCTAssertTrue(f.state.reviewing && f.state.guidanceRequested)
        XCTAssertEqual(f.requests, [Preferences.defaultModel, Preferences.defaultPlannerModel])
        f.state.backToKeys()
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(choice, captureID: nil)
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, choice.reply)
        XCTAssertTrue(f.state.hasUndo)
        f.state.undo()
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, "")
        XCTAssertFalse(f.state.hasUndo)
    }

    @MainActor func testDraftPreviewRequiresTapAndUndoRestoresOriginal() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.board.string = "¿Estás libre mañana?"
        f.state.openClipboardIfEnabled()
        try await f.waitFor { f.state.incoming.finished && f.state.chat.coaching != nil }
        XCTAssertEqual(f.state.incoming.translation, "Are you free tomorrow?")
        let original = "I need to check first"
        f.state.type(original)
        try await f.waitFor { f.state.outgoing.finished }
        XCTAssertEqual(f.host.field.text, original)
        f.state.useDraftTranslation()
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, "Tengo que comprobarlo")
        f.state.undo()
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, original)
    }

    @MainActor func testMovingToAnotherFieldInvalidatesReply() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.state.pasteAndSuggest("Are you free tomorrow?")
        try await f.waitFor { f.state.chat.coaching != nil }
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.host.field.documentIdentifier = UUID()
        f.state.sync()
        f.state.applyInline(choice, captureID: nil)
        f.state.requestGuidance()
        XCTAssertTrue(f.host.field.text.isEmpty)
        XCTAssertNil(f.state.chat.coaching)
        XCTAssertEqual(f.requests, [Preferences.defaultModel])
    }

    @MainActor func testExistingDraftIsNotSentByUnrelatedCopy() async throws {
        let f = try Fixture(automatic: true)
        defer { f.close() }
        f.state.type("I need to check first")
        f.board.string = "¿Estás libre mañana?"
        f.state.openClipboardIfEnabled()
        try await f.waitFor { f.state.incoming.finished }
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertEqual(f.requests.count, 1)
        XCTAssertNil(f.state.chat.coaching)
        XCTAssertTrue(f.state.outgoing.source.isEmpty)
        XCTAssertEqual(f.host.field.text, "I need to check first")
    }

    @MainActor func testFailedPracticeReadInvalidatesOnlyAutomaticPractice() throws {
        let f = try Fixture(automatic:true,connected:false)
        defer { f.close() }
        func copy(_ sample: KeyboardPracticeSample) {
            f.board.setItems([[UTType.utf8PlainText.identifier:sample.message,
                               KeyboardPracticeSample.marker:Data(sample.rawValue.utf8)]])
        }
        copy(.plans)
        f.state.openClipboardIfEnabled()
        XCTAssertEqual(f.state.chat.practice,.plans)
        XCTAssertNotNil(KeyboardSetupCheck.load().automaticPasteAt)
        // No real clipboard activity is recorded as practice.
        f.board.string = "Meet tomorrow?"
        f.state.openClipboardIfEnabled()
        XCTAssertNotNil(KeyboardSetupCheck.load().automaticPasteAt)
        copy(.spanish)
        var attempted = false
        f.state.openClipboardIfEnabled { _ in attempted = true; return nil }
        XCTAssertTrue(attempted)
        XCTAssertNil(KeyboardSetupCheck.load().automaticPasteAt)
        XCTAssertTrue(KeyboardSetupCheck.load().isVerified)
        f.state.pasteAndSuggest(KeyboardPracticeSample.spanish.message)
        XCTAssertEqual(f.state.chat.practice,.spanish)
        XCTAssertTrue(KeyboardSetupCheck.load().checkedSample(automatic:false))
        XCTAssertFalse(KeyboardSetupCheck.load().checkedSample(automatic:true))
        copy(.plans)
        f.state.openClipboardIfEnabled()
        XCTAssertEqual(f.state.chat.practice,.plans)
        XCTAssertNotNil(KeyboardSetupCheck.load().automaticPasteAt)
        XCTAssertTrue(f.requests.isEmpty)
    }

    func testOpeningKeyboardIsNotACompletedSample() {
        let now = Date()
        let keyboard = KeyboardSetupCheck(keyboardAvailableAt:now)
        XCTAssertFalse(keyboard.checkedSample(automatic:true))
        XCTAssertFalse(keyboard.checkedSample(automatic:false))
        let auto = KeyboardSetupCheck(keyboardAvailableAt:now,automaticPasteAt:now)
        XCTAssertTrue(auto.checkedSample(automatic:true))
        XCTAssertFalse(auto.checkedSample(automatic:false))
        let manual = KeyboardSetupCheck(keyboardAvailableAt:now,manualPasteAt:now)
        XCTAssertFalse(manual.checkedSample(automatic:true))
        XCTAssertTrue(manual.checkedSample(automatic:false))
        XCTAssertFalse(KeyboardSetupCheck(automaticPasteAt:now).checkedSample(automatic:true))
    }

    @MainActor func testManualPracticeDoesNotContactConfiguredProvider() async throws {
        let f = try Fixture(automatic: false)
        defer { f.close() }
        let sample = KeyboardPracticeSample.plans
        f.board.setItems([[UTType.utf8PlainText.identifier: sample.message,
                           KeyboardPracticeSample.marker: Data(sample.rawValue.utf8)]])
        f.state.openClipboardIfEnabled()
        XCTAssertNil(f.state.chat.practice)
        let start = Date()
        f.state.pasteAndSuggest(sample.message)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(KeyboardSetupCheck.load().manualPasteAt),start)
        XCTAssertEqual(f.state.chat.practice, .plans)
        f.state.requestGuidance()
        let choice = try XCTUnwrap(f.state.chat.coaching?.replies.first)
        f.state.applyInline(choice, captureID: nil)
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, choice.reply)
        XCTAssertNil(f.state.chat.practice)
        XCTAssertTrue(f.requests.isEmpty)
    }

    @MainActor func testPracticeWithoutAPIKey() async throws {
        let f = try Fixture(automatic: true, connected: false)
        defer { f.close() }
        let sample = KeyboardPracticeSample.spanish
        f.board.setItems([[UTType.utf8PlainText.identifier: sample.message,
                           KeyboardPracticeSample.marker: Data(sample.rawValue.utf8)]])
        f.state.openClipboardIfEnabled()
        try await f.waitFor { f.state.chat.coaching != nil }
        let options = try XCTUnwrap(f.state.chat.coaching?.replies)
        XCTAssertEqual(options.count, 3)
        XCTAssertEqual(f.state.chat.practice, .spanish)
        XCTAssertTrue(options.allSatisfy { !$0.meaning.isEmpty })
        f.state.requestGuidance()
        try await f.waitFor { !f.state.chat.thinking }
        XCTAssertTrue(f.state.guidanceRequested)
        f.state.applyInline(options[0], captureID: nil)
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, options[0].reply)
        f.state.undo()
        try await f.waitFor { !f.state.editing }
        XCTAssertEqual(f.host.field.text, "")
        XCTAssertTrue(f.requests.isEmpty)
    }
}
