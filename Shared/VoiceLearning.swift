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
        guard text.hasVisibleText, text.unicodeScalars.count <= 600, text != original.trimmingCharacters(in: .whitespacesAndNewlines)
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

    /// Called at both entry points and again at request time for old records.
    /// Keep code-switching and digit spellings that the clipboard must review.
    static func checkedWording(_ raw: String) throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasVisibleText else { throw TranslateIssue("Enter a message you would send.") }
        guard text.unicodeScalars.count <= 600 else {
            throw TranslateIssue("Use a shorter example, up to 600 characters.")
        }
        let clean = scrub(text)
        guard clean.unicodeScalars.count <= 600 else {
            throw TranslateIssue("Use a shorter example.")
        }
        guard !ClipboardFilter.containsPrivateValue(clean) else {
            throw TranslateIssue("Remove passwords or codes from this example.")
        }
        return clean
    }

    /// Check the lines together too. A credential label on one line must not
    /// leave the value on the next line available as an example.
    static func generalExamples(_ raw: String) throws -> [String] {
        let lines = raw.split(maxSplits: 40, whereSeparator: \.isNewline).prefix(40)
        let clean = try lines.compactMap { line -> String? in
            let text = line.trimmingCharacters(in: .whitespaces)
            return text.hasVisibleText ? try checkedWording(text) : nil
        }
        guard !ClipboardFilter.containsPrivateValue(clean.joined(separator: "\n")) else {
            throw TranslateIssue("Remove passwords or codes from your examples.")
        }
        var available = 6_000
        return Array(clean.prefix { line in
            available -= line.utf16.count
            return available >= 0
        })
    }

    static func personalExamples(_ examples: [SavedChat.Wording]) -> [String] {
        // A saved chat holds at most 24 examples. Filter the original
        // sequence before dropping invalid entries or applying the window.
        let rows = examples.suffix(24).map(\.text)
        let excluded = ClipboardFilter.privateExampleIndices(rows)
        let selected = rows.indices.suffix(8).compactMap { index -> String? in
            guard !excluded.contains(index) else { return nil }
            return try? checkedWording(rows[index])
        }
        // Excluding an invalid example can bring two fragments together.
        let joined = ClipboardFilter.privateExampleIndices(selected)
        return selected.indices.compactMap { joined.contains($0) ? nil : selected[$0] }
    }

    static func promptSection(_ examples: [SavedChat.Wording]) -> [String] {
        let clean = personalExamples(examples)
        guard !clean.isEmpty else { return [] }
        return ["", "Examples of my wording saved for this conversation. Use only their style:"]
            + clean.map { "- " + $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
    }
}

/// The only vocabulary that passive typing can contribute to a model request.
/// No observed words, contacts, message IDs, timestamps or counts go on the wire.
enum WritingCue: String, Codable, CaseIterable, Sendable {
    case lowercase = "lowercase starts"
    case sentenceCase = "sentence case"
    case brief = "short phrasing"
    case noPeriod = "omit final periods"
    case periods = "use final periods"
    case shorthand = "casual abbreviations"
    case emphatic = "expressive punctuation"
    case noEmoji = "rarely use emoji"
    case emoji = "emoji when appropriate"
    case arabizi = "keep Arabizi spellings when present"

    static func instruction(_ cues: [Self]) -> String {
        guard !cues.isEmpty else { return "" }
        return "My usual texting style: " + cues.map(\.rawValue).joined(separator: ", ")
            + ". Prefer my actual wording and this chat over these tendencies. Preserve meaning, names and the requested language."
    }
}

/// One transient vote, reduced on the device. Never serialize the draft or its individual vote.
struct DraftStyle: Sendable {
    let lowercase: Bool?
    let brief, shorthand, emphatic, emoji, arabizi: Bool
    let period: Bool?

    init?(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...600).contains(line.unicodeScalars.count), !line.contains("@"),
              !line.contains(where: \.isNewline), line.filter(\.isLetter).count >= 2,
              ClipboardFilter.allows(line) || ClipboardFilter.canReviewArabiziSelection(line)
        else { return nil }
        let words = line.lowercased().split { !$0.isLetter && !$0.isNumber }
        lowercase = line.first(where: { $0.isLowercase || $0.isUppercase })?.isLowercase
        brief = words.count <= 6
        let abbreviations: Set<Substring> = ["u","ur","pls","plz","rn","wbu","wyd","idk","btw","omw","tbh","q","xq","tmb","tb","pq","vc","mdr","stp"]
        shorthand = words.contains { abbreviations.contains($0) }
        emphatic = ["??", "!!", "?!", "!?"].contains(where: line.contains)
        emoji = VoiceBank.hasEmoji(line)
        arabizi = LanguageDetector.usesArabiziSpelling(line)
        if line.hasSuffix(".") { period = true }
        else if line.last?.isLetter == true || line.last?.isNumber == true { period = false }
        else { period = nil }
    }
}

/// Session-only comparison. Do not retain text or reward unchanged model traits.
/// Match words, digits and internal punctuation conservatively. A different day,
/// amount, negation or question is not evidence about someone's style.
struct StyleEdit: Sendable {
    let before: DraftStyle
    private let signature: Int
    init?(_ text: String) {
        guard let sample = DraftStyle(text) else { return nil }
        before = sample
        signature = Self.signature(text)
    }
    private static func signature(_ text: String) -> Int {
        let words = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "¿¡. !"))
            .replacingOccurrences(of: #"\?+$"#, with: "?", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).map { word -> String in
                switch word {
                case "you", "u": return "you"
                case "que", "q": return "que"
                case "você", "vc": return "você"
                case "please", "pls": return "please"
                default: return String(word)
                }
            }
        return words.hashValue
    }
    func match(_ text: String) -> DraftStyle? {
        guard Self.signature(text) == signature, let after = DraftStyle(text),
              before.lowercase != after.lowercase || before.period != after.period ||
              before.shorthand != after.shorthand || before.emphatic != after.emphatic else { return nil }
        return after
    }
}

struct TypingStyle: Codable, Equatable, Sendable {
    // Invalidates pending work when paused, reset or re-enabled.
    private(set) var permission: UUID?
    private(set) var samples = 0
    var enabled: Bool { permission != nil }

    private struct Rate: Codable, Equatable, Sendable {
        var seen = 0
        var yes = 0
        mutating func add(_ value: Bool?) {
            guard let value else { return }
            if seen >= 32 { seen /= 2; yes /= 2 }
            seen += 1
            if value { yes += 1 }
        }
        var high: Bool { seen >= 3 && yes * 3 >= seen * 2 }
        var low: Bool { seen >= 3 && yes * 3 <= seen }
        var repeated: Bool { seen >= 3 && yes >= 2 && yes * 4 >= seen }
    }
    private var lower = Rate(), brief = Rate(), period = Rate(), shorthand = Rate()
    private var emphatic = Rate(), emoji = Rate(), arabizi = Rate()

    mutating func record(_ sample: DraftStyle) {
        lower.add(sample.lowercase)
        brief.add(sample.brief)
        period.add(sample.period)
        shorthand.add(sample.shorthand)
        emphatic.add(sample.emphatic)
        emoji.add(sample.emoji)
        arabizi.add(sample.arabizi)
        samples = min(999_999, samples + 1)
    }

    mutating func recordEdit(from before: DraftStyle, to after: DraftStyle) {
        // Each correction has twice the weight of an ordinary observation.
        for _ in 0..<2 {
            if before.lowercase != after.lowercase { lower.add(after.lowercase) }
            if before.period != after.period { period.add(after.period) }
            if before.shorthand != after.shorthand { shorthand.add(after.shorthand) }
            if before.emphatic != after.emphatic { emphatic.add(after.emphatic) }
        }
        samples = min(999_999, samples + 1)
    }

    var cues: [WritingCue] {
        guard samples >= 3 else { return [] }
        var result: [WritingCue] = []
        if lower.high { result.append(.lowercase) }
        if lower.low { result.append(.sentenceCase) }
        if brief.high { result.append(.brief) }
        if period.high { result.append(.periods) }
        if period.low { result.append(.noPeriod) }
        if shorthand.repeated { result.append(.shorthand) }
        if emphatic.repeated { result.append(.emphatic) }
        if emoji.repeated { result.append(.emoji) }
        if emoji.seen >= 5 && emoji.yes * 10 < emoji.seen { result.append(.noEmoji) }
        if arabizi.repeated { result.append(.arabizi) }
        return result
    }

    // Optional fields keep pre-library profiles decodable and opt everyone out by default.
    private var library: WordingLibrary?
    private var review: Bool?
    var reviewsEdits: Bool { enabled && review == true }
    var wording: WordingLibrary {
        get { library ?? WordingLibrary() }
        set { library = newValue }
    }
    mutating func setEnabled(_ enabled: Bool) {
        permission = enabled ? UUID() : nil
        if !enabled { setReview(false) }
    }
    mutating func setReview(_ active: Bool) {
        review = active && enabled
        if enabled { permission = UUID() }
        if !reviewsEdits { library?.clearPending() }
    }
    mutating func eraseHabits() {
        var kept = wording
        kept.clearPending()
        self = Self()
        wording = kept
    }
    mutating func propose(before: String, after: String) {
        guard reviewsEdits else { return }
        wording.propose(before: before, after: after)
    }
    var activeCues: [WritingCue] { enabled ? cues : [] }

    private static let service = "NextBubble Typing Style"
    private static let key = "counters-v1"

    static func load() throws -> Self {
        try Vault.load(Self.self, account: key, service: service) ?? Self()
    }

    /// Keyboard writers can only update an existing grant. A stale write
    /// cannot recreate a deleted profile or overwrite a newer choice.
    @discardableResult
    static func update(owner: Vault.CaptureContext, permission: UUID? = nil,
                       _ change: (inout Self) throws -> Void) throws -> Self {
        try owner.withCurrent {
            for _ in 0..<4 {
                let current = try Vault.loadRevisioned(Self.self, account: key, service: service)
                var value = current?.value ?? Self()
                if let permission, value.permission != permission { return value }
                try change(&value)
                if let current {
                    if try Vault.replaceRevisioned(value, account: key, service: service, revision: current.revision) {
                        return value
                    }
                } else if try Vault.insertRevisioned(value, account: key, service: service) { return value }
            }
            throw TranslateIssue("Your typing preferences changed. Try again.")
        }
    }
}

/// The language of an approved example is chosen by the author. A mixed
/// conversation must never draw from a monolingual fallback.
enum WordingLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case en, arabizi, es, pt, fr, it, de
    var id: Self { self }
    var name: String { ChatLanguage(rawValue: rawValue)?.name ?? "Arabizi + English" }
    init(_ language: ChatLanguage, mixed: Bool = false) {
        self = mixed ? .arabizi : Self(rawValue: language.rawValue)!
    }
    static func suggest(_ text: String, fallback: ChatLanguage) -> Self {
        if LanguageDetector.usesArabiziSpelling(text) { return .arabizi }
        return Self(LanguageDetector.confidentLanguage(in: text) ?? fallback)
    }
}

/// A separate choice from aggregate habits. Only approved entries are style
/// examples. Original AI drafts in the review queue stay on this device.
struct WordingLibrary: Codable, Equatable, Sendable {
    struct Edit: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let before, after: String
        var spelling: [String]? {
            // One contiguous replacement, with some unchanged context. Never
            // automatically assign a meaning to the change, even after repeats.
            let words: (String) -> [String] = { line in
                line.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
            }
            var left = words(before), right = words(after)
            let total = left.count
            while let first = left.first, first == right.first { left.removeFirst(); right.removeFirst() }
            while let last = left.last, last == right.last { left.removeLast(); right.removeLast() }
            guard left.count < total, (1...3).contains(left.count), right.count == 1,
                  left.allSatisfy({ $0.allSatisfy(\.isLetter) }), right[0].allSatisfy(\.isLetter)
            else { return nil }
            return [left.joined(separator: " "), right[0]]
        }
    }

    struct Entry: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let language: WordingLanguage
        let text: String
        let insteadOf: String?
        let corrected: Bool
        var display: String { insteadOf.map { "\($0) → \(text)" } ?? text }
    }

    private(set) var pending: [Edit] = []
    private(set) var entries: [Entry] = []
    var paused = false

    mutating func clearPending() { pending.removeAll() }
    mutating func remove(_ id: UUID) {
        pending.removeAll { $0.id == id }
        entries.removeAll { $0.id == id }
    }

    private static func safe(_ text: String) -> Bool {
        !text.contains(where: \.isNewline) && text.utf8.count <= 320 &&
        !text.contains("@") && VoiceLearning.scrub(text) == text &&
        (ClipboardFilter.allows(text) || ClipboardFilter.canReviewArabiziSelection(text))
    }

    mutating func propose(before: String, after: String) {
        guard before != after, Self.safe(before), Self.safe(after),
              !ClipboardFilter.containsPrivateValue(before + "\n" + after),
              !pending.contains(where: { $0.before == before && $0.after == after }) else { return }
        pending.insert(Edit(id: UUID(), before: before, after: after), at: 0)
        pending = Array(pending.prefix(5))
    }

    mutating func approve(_ raw: String, in language: WordingLanguage, insteadOf source: String? = nil,
                          reviewing id: UUID? = nil, replacing old: UUID? = nil, corrected: Bool = false) throws {
        if let id, !pending.contains(where: { $0.id == id }) { throw TranslateIssue("This edit is no longer available.") }
        if let old, !entries.contains(where: { $0.id == old }) { throw TranslateIssue("That example has changed.") }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let from = source?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.safe(text), from.map(Self.safe) ?? true else {
            throw TranslateIssue("Use a short line without links, contact details or codes.")
        }
        if let from {
            guard from != text, [from,text].allSatisfy({ phrase in
                phrase.count <= 40 && phrase.split(separator: " ").count <= 4 &&
                phrase.allSatisfy { $0.isLetter || $0.isNumber || " '’-".contains($0) }
            }) else { throw TranslateIssue("Use two different words or short phrases, up to four words each.") }
        }
        let entry = Entry(id: UUID(), language: language, text: text, insteadOf: from, corrected: id != nil || corrected)
        var next = entries.filter { item in
            if item.id == old { return false }
            guard item.language == language else { return true }
            if let from { return item.insteadOf?.lowercased() != from.lowercased() }
            return item.insteadOf != nil || item.text != text
        }
        next.insert(entry, at: 0)
        guard next.count <= 32 else { throw TranslateIssue("Remove an example to make space. You can keep 32.") }
        guard ClipboardFilter.privateExampleIndices(next.flatMap { [$0.insteadOf, $0.text].compactMap { $0 } }).isEmpty
        else { throw TranslateIssue("Remove private details from your wording.") }
        entries = next
        if let id { remove(id) }
    }

    /// Keep confirmed spellings and edited wording ahead of generic examples.
    /// No implicit word replacement. A spelling never changes the AI's intent.
    func examples(for language: WordingLanguage, context: String, polish: Bool = false) -> [String] {
        guard !paused else { return [] }
        let tokens: (String) -> [String] = { text in
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let terms = tokens(context)
        let words = Set(terms)
        var ranked: [(Int, Int, String)] = []
        for (index, item) in entries.enumerated() where item.language == language {
            guard Self.safe(item.text) else { continue }
            if let from = item.insteadOf {
                guard Self.safe(from) else { continue }
                let match = terms.windowsContain(tokens(from))
                if polish && !match { continue }
                ranked.append((match ? 6 : 2, index, item.display))
            } else if !polish {
                let overlap = words.intersection(tokens(item.text)).filter { $0.count > 2 }.count
                ranked.append(((item.corrected ? 3 : 1) + min(2, overlap), index, item.text))
            }
        }
        let selected = ranked.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }.prefix(3).map(\.2)
        return ClipboardFilter.privateExampleIndices(selected).isEmpty ? selected : []
    }
}

private extension Array where Element == String {
    func windowsContain(_ phrase: [String]) -> Bool {
        guard !phrase.isEmpty, count >= phrase.count else { return false }
        return (0...(count - phrase.count)).contains { self[$0...].starts(with: phrase) }
    }
}
