#if !NEXTBUBBLE_HOSTED
import XCTest
import UIKit
@testable import KeyboardHost

@MainActor private final class SelectionProxy: NSObject, UITextDocumentProxy {
    let field = UITextField()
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
    func insertText(_ value:String) { field.insertText(value) }
    func deleteBackward() { field.deleteBackward() }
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
            let result = messages[0]["content"]!.contains("Lightly clean up") ? "can we meet?" :
                messages.last!["content"]! == "Can we meet tomorrow?" ? "¿Quedamos mañana?" : "Are you free tomorrow?"
            payload = Data("data: {\"choices\":[{\"delta\":{\"content\":\"\(result)\"}}]}\n\ndata: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n".utf8)
        } else {
            let choices = ["¿A qué hora?","Puede ser","Otro día"].map { ["style":"Reply","reply":$0,"meaning":"Example"] }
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
        XCTAssertEqual(f.host.proxy.field.text,"before ¿Quedamos mañana? after")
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
        XCTAssertEqual(f.host.proxy.field.text,"before ¿A qué hora? after")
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
