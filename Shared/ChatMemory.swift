import Foundation

struct Turn: Codable, Equatable {
    enum Speaker: String, Codable { case them, me }
    let speaker: Speaker
    let text: String
    var language: ChatLanguage?
    let at: Date
    // Only a reviewed sequence can establish adjacency. Older archives and
    // independent copies carry no such evidence, even with identical dates.
    var followsIncoming: Bool?
    // No contents, count, or identity of an omitted message is retained.
    var gapBefore: Bool?
}

/// The most recent attributable messages for one conversation.
struct ChatThread: Codable, Equatable {
    private(set) var turns: [Turn] = []
    private(set) var updated = Date.distantPast

    static let maxTurns = 100
    // Use the provider's Unicode scalar limits. Drop whole old turns only
    // when assembling a request. Never remove the ending of a saved message.
    static let maxTextLength = 6_000
    static let maxContextLength = 24_000

    static func messageIssue(_ text: String) -> String? {
        guard text.hasVisibleText else { return "Enter a visible message." }
        guard text.unicodeScalars.count <= maxTextLength else {
            return "This message is too long. Shorten it or save it in parts. The limit is 6,000 characters, and some emoji count as several."
        }
        return nil
    }

    var isEmpty: Bool { turns.isEmpty }

    mutating func add(_ speaker: Turn.Speaker, _ raw: String, language: ChatLanguage?, now: Date = Date(),
                      deduplicate: Bool = true, followsIncoming: Bool = false, gapBefore: Bool = false) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        updated = max(updated, now)
        // Copying the same bubble twice, or reversing a translation, shouldn't duplicate it.
        if deduplicate, !gapBefore, let last = turns.last, last.speaker == speaker, last.text == text {
            if let language { turns[turns.count - 1].language = language }
            return
        }
        let adjacent = followsIncoming && !gapBefore && speaker == .them && turns.last?.speaker == .them
        turns.append(Turn(speaker: speaker, text: text, language: language, at: now,
                          followsIncoming: adjacent ? true : nil, gapBefore: gapBefore ? true : nil))
        if turns.count > Self.maxTurns { turns.removeFirst(turns.count - Self.maxTurns) }
    }

    func recent(_ count: Int) -> [Turn] { Array(turns.suffix(count)) }

    func prefix(_ count: Int) -> ChatThread {
        var thread = self
        thread.turns = Array(turns.prefix(count))
        thread.updated = thread.turns.last?.at ?? .distantPast
        return thread
    }

    // Keep the accepted, uninterrupted run together for both the reply and
    // its translation. Independent copies and omitted rows break adjacency.
    static func incomingRun(in visible: ArraySlice<Turn>) -> ArraySlice<Turn> {
        guard let end = visible.lastIndex(where: { $0.speaker == .them }) else { return [] }
        var start = end
        while start > visible.startIndex, visible[start].followsIncoming == true, visible[start].gapBefore != true,
              visible[start - 1].speaker == .them {
            start -= 1
        }
        return visible[start...end]
    }

    var incomingText: String? {
        let run = Self.incomingRun(in: turns[...])
        return run.isEmpty ? nil : run.map(\.text).joined(separator: "\n")
    }

    static func needsQuestion(_ turns: [Turn]) -> Bool {
        unansweredFragment(turns) != nil
    }

    /// An extra "ok" or reaction doesn't supply the missing question.
    /// Never look across an exclusion or count a standalone emoji as "yes".
    static func unansweredFragment(_ turns: [Turn]) -> ArraySlice<Turn>? {
        var foundAnswer = false
        for index in turns.indices.reversed() {
            let turn = turns[index]
            guard turn.speaker == .them else { return nil }
            if LanguageDetector.needsEarlierMessage(turn.text) {
                foundAnswer = true
            } else {
                guard turn.text.utf8.count <= 96, turn.text.contains(where: LanguageDetector.isReaction),
                      turn.text.allSatisfy({ $0.isWhitespace || LanguageDetector.isReaction($0) }) else { return nil }
            }
            if turn.gapBefore == true || index == turns.startIndex {
                return foundAnswer ? turns[index...] : nil
            }
        }
        return nil
    }

    static func transcript(_ turns: [Turn]) -> String {
        turns.enumerated().map { index, turn in
            let gap = index > 0 && turn.gapBefore == true ? "[Messages omitted]\n" : ""
            return gap + (turn.speaker == .them ? "Them: " : "Me: ") + turn.text
        }.joined(separator: "\n")
    }
}

struct SavedChat: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var thread: ChatThread
    let source: String?
    var autoTranslate: ChatLanguage?

    /// Explicit second-person grammar, independent of anyone's name or identity.
    /// Older chats and new screenshots have no preference until the user picks one.
    enum AddressForm: String, Codable, CaseIterable, Sendable {
        case masculine, feminine, group

        var label: String {
            switch self {
            case .masculine: return "Masculine"
            case .feminine: return "Feminine"
            case .group: return "Group"
            }
        }

        var instruction: String {
            let form: String
            switch self {
            case .masculine: form = "masculine singular"
            case .feminine: form = "feminine singular"
            case .group: form = "plural"
            }
            return "When the language distinguishes forms of address, use \(form) for the recipient only. Preserve the speaker and meaning."
        }
    }

    fileprivate(set) var addressForm: AddressForm?

    // Explicit, local selection. Matching IDs in two profiles do not establish
    // the same audience. Older chats decode with no selection.
    struct Audience: Codable, Equatable, Sendable {
        let seed: String
        let id: String
    }
    var audience: Audience?

    /// Optional so conversations saved before Remember remain readable.
    struct Wording: Identifiable, Codable, Equatable, Sendable {
        let id: UUID
        let text: String
    }
    private(set) var wording: [Wording]?

    // Only the keyboard that made the edit holds this in memory. An undo
    // must not resurrect wording removed independently in the companion.
    struct WordingUndo {
        fileprivate let chatID: UUID
        fileprivate let inserted: UUID
        fileprivate let displaced: Wording?
        fileprivate let resultingIDs: [UUID]
    }

    @discardableResult
    mutating func remember(_ example: Wording) -> WordingUndo {
        let limit = 24
        let previous = wording ?? []
        let next = Array(previous.suffix(limit - 1)) + [example]
        wording = next
        return WordingUndo(chatID: id, inserted: example.id,
                           displaced: previous.count == limit ? previous.first : nil,
                           resultingIDs: next.map(\.id))
    }

    mutating func undoRemember(_ undo: WordingUndo) {
        guard id == undo.chatID else { return }
        let unchanged = wording?.map(\.id) == undo.resultingIDs
        forget(undo.inserted)
        if unchanged, let displaced = undo.displaced { wording?.insert(displaced, at: 0) }
    }

    mutating func forget(_ exampleID: UUID) {
        wording?.removeAll { $0.id == exampleID }
        if wording?.isEmpty == true { wording = nil }
    }

    init(id: UUID = UUID(), name: String, thread: ChatThread = ChatThread(), source: String? = nil) {
        self.id = id
        self.name = name
        self.thread = thread
        self.source = source
    }

    mutating func add(_ speaker: Turn.Speaker, _ raw: String, language: ChatLanguage?, now: Date = Date()) {
        thread.add(speaker, raw, language: language, now: now)
    }
}

/// One device-only Keychain item per named chat, separate from preferences and legacy history.
struct SavedChatStore {
    static let keychain = SavedChatStore()
    private let service = "Smart Translate Saved Chats"

    /// Home needs only the account identifiers, never the transcripts.
    func count() throws -> Int {
        try Vault.accounts(service: service).compactMap(UUID.init(uuidString:)).count
    }

    func list() throws -> [SavedChat] {
        try Vault.accounts(service: service)
            .compactMap { UUID(uuidString: $0) }
            .compactMap { try load(id: $0) }
            .sorted {
                let comparison = $0.name.localizedStandardCompare($1.name)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                if $0.thread.updated != $1.thread.updated { return $0.thread.updated > $1.thread.updated }
                return $0.id.uuidString < $1.id.uuidString
            }
    }

    func load(id: UUID) throws -> SavedChat? {
        try Vault.load(SavedChat.self, account: id.uuidString, service: service)
    }

    /// Returns false if a chat with this ID already exists.
    @discardableResult
    func save(_ chat: SavedChat) throws -> Bool {
        for turn in chat.thread.turns {
            if let issue = ChatThread.messageIssue(turn.text) { throw TranslateIssue(issue) }
        }
        return try Vault.insertRevisioned(chat, account: chat.id.uuidString, service: service)
    }

    func append(id: UUID, speaker: Turn.Speaker, text: String, language: ChatLanguage?) throws -> SavedChat {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let issue = ChatThread.messageIssue(trimmed) { throw TranslateIssue(issue) }
        return try mutate(id: id) { chat in
            chat.add(speaker, trimmed, language: language)
        }.chat
    }

    /// Merge unrelated edits, but never overwrite another address choice
    /// made after this settings screen opened.
    @discardableResult
    func setAddressForm(_ form: SavedChat.AddressForm?, in expected: SavedChat) throws -> SavedChat {
        try mutate(id: expected.id) { chat in
            guard chat.addressForm == expected.addressForm || chat.addressForm == form else {
                throw TranslateIssue("The form of address changed. Reopen this chat and try again.")
            }
            chat.addressForm = form
        }.chat
    }

    @discardableResult
    func setAudience(_ audience: SavedChat.Audience?, in expected: SavedChat) throws -> SavedChat {
        try mutate(id: expected.id) { chat in
            guard chat.audience == expected.audience || chat.audience == audience else {
                throw TranslateIssue("Saved chat changed. Choose it again.")
            }
            chat.audience = audience
        }.chat
    }

    @discardableResult
    func remember(_ example: SavedChat.Wording, in chatID: UUID) throws -> SavedChat {
        try mutate(id: chatID) { $0.remember(example) }.chat
    }

    func rememberEdit(_ example: SavedChat.Wording, in expected: SavedChat) throws
        -> (chat: SavedChat, undo: SavedChat.WordingUndo) {
        let saved = try mutate(id: expected.id) { chat in
            guard chat == expected else {
                throw TranslateIssue("Saved chat changed. Choose it again.")
            }
            return chat.remember(example)
        }
        return (saved.chat, saved.result)
    }

    func undoRemember(_ undo: SavedChat.WordingUndo) throws -> SavedChat {
        try mutate(id: undo.chatID) { $0.undoRemember(undo) }.chat
    }

    @discardableResult
    func forget(_ exampleID: UUID, in chatID: UUID) throws -> SavedChat {
        try mutate(id: chatID) { $0.forget(exampleID) }.chat
    }

    func continueChat(id: UUID, with capture: ChatCapture,
                      expected: SavedChat? = nil) throws -> (chat: SavedChat, continuation: CaptureContinuation) {
        for turn in capture.thread.turns {
            if let issue = ChatThread.messageIssue(turn.text) { throw TranslateIssue(issue) }
        }
        let updated = try mutate(id: id) { chat in
            if let expected, expected != chat {
                throw TranslateIssue("The saved conversation changed. Review the screenshot and choose the chat again.")
            }
            let continuation = CaptureContinuation.build(archive: chat.thread, capture: capture)
            if case .extended = continuation.outcome { chat.thread = continuation.thread }
            return continuation
        }
        return (updated.chat, updated.result)
    }

    private func mutate<Result>(id: UUID, _ change: (inout SavedChat) throws -> Result) throws
        -> (chat: SavedChat, result: Result) {
        let account = id.uuidString
        // Re-evaluate the change against the latest snapshot if the other process wrote first.
        for _ in 0..<4 {
            guard let record = try Vault.loadRevisioned(SavedChat.self, account: account, service: service) else {
                throw TranslateIssue("This saved chat is no longer available.")
            }
            var chat = record.value
            let result = try change(&chat)
            if chat == record.value { return (chat, result) }
            if try Vault.replaceRevisioned(chat, account: account, service: service, revision: record.revision) {
                return (chat, result)
            }
        }
        throw TranslateIssue("This chat is being updated. Try again.")
    }

    /// Remove by account so a damaged record cannot make its contents undeletable.
    func removeAll() throws {
        for account in try Vault.accounts(service: service) {
            try Vault.remove(account: account, service: service)
        }
    }

    func remove(unchanged expected: SavedChat) throws {
        let account = expected.id.uuidString
        guard let record = try Vault.loadRevisioned(SavedChat.self, account: account, service: service),
              record.value == expected,
              try Vault.removeRevisioned(account: account, service: service, revision: record.revision) else {
            throw TranslateIssue("This chat changed. Reopen it before removing it.")
        }
    }

    func remove(id: UUID) throws {
        try Vault.remove(account: id.uuidString, service: service)
    }
}
