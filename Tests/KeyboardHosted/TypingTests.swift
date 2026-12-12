import UIKit
import XCTest
@testable import KeyboardHost

@MainActor private final class TypingField: NSObject, UITextDocumentProxy {
    private let input = UITextField()
    var text: String { input.text ?? "" }
    var documentIdentifier = UUID()
    var documentContextBeforeInput: String? { text }
    var documentContextAfterInput: String? { "" }
    var documentInputMode: UITextInputMode? { nil }
    var selectedText: String? { nil }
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
    override var hasFullAccess: Bool { false }
    override var needsInputModeSwitchKey: Bool { false }
}

final class TypingTests: XCTestCase {
    @MainActor private func settle(_ state: KeyboardState) async throws {
        for _ in 0..<100 where state.editing { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(state.editing)
    }

    @MainActor func testSpaceCorrectsOfflineAndBackspaceAcceptsOriginal() async throws {
        let host = TypingHost()
        let state = KeyboardState()
        state.owner = host
        defer { state.disappear() }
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
        defer { UserDefaults.standard.set(prior, forKey: key); state.disappear() }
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
