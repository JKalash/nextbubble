import Foundation

/// A temporary link from an inserted suggestion to the saved conversation
/// the user chose. The keyboard never treats an empty field as a send.
struct ReplyEdit {
    let chatID: UUID
    let name: String
    let document: UUID
    let original: String
    let started: Date

    init?(chatID: UUID?, name: String?, field: DraftExcerpt, suggestion: String, now: Date = Date()) {
        guard let chatID, let name, !field.hasSelection,
              (field.before ?? "").isEmpty, (field.after ?? "").isEmpty else { return nil }
        self.chatID = chatID
        self.name = name
        document = field.document
        original = suggestion
        started = now
    }

    func isCurrent(_ field: DraftExcerpt, now: Date = Date()) -> Bool {
        field.document == document && (0..<600).contains(now.timeIntervalSince(started))
            && (field.hasSelection || !(field.before ?? "").isEmpty || !(field.after ?? "").isEmpty)
    }

    func editedText(_ field: DraftExcerpt, now: Date = Date()) -> String? {
        guard isCurrent(field, now: now), !field.hasSelection else { return nil }
        let text = ((field.before ?? "") + (field.after ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...600).contains(text.count), text != original.trimmingCharacters(in: .whitespacesAndNewlines)
        else { return nil }
        return text
    }
}

enum VoiceLearning {
    // Older builds stored inferred sends separately. They are never used as examples.
    static func hasLegacyData() throws -> Bool {
        try Vault.accounts(service: "Smart Translate Voice").contains("learned")
    }

    static func forgetLegacyData() throws {
        try Vault.remove(account: "learned", service: "Smart Translate Voice")
    }

    private static let patterns: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: #"[\w.+-]+@[\w-]+\.[\w.]+"#), "[email]"),
        (try! NSRegularExpression(pattern: #"(https?://|www\.)\S+"#, options: .caseInsensitive), "[link]"),
        (try! NSRegularExpression(pattern: #"\+?\d[\d  ().-]{7,}\d"#), "[phone]")
    ]

    static func scrub(_ text: String) -> String {
        patterns.reduce(text) { text, rule in
            rule.0.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: rule.1)
        }
    }

    static func promptSection(_ examples: [SavedChat.Wording]) -> [String] {
        guard !examples.isEmpty else { return [] }
        return ["", "Examples of my wording saved for this conversation. Use only their style:"]
            + examples.suffix(8).map { "- " + $0.text.split(whereSeparator: \.isNewline).joined(separator: " ") }
    }
}
