import Foundation

/// A reviewable view of one screenshot. Recognized text stays separate from saved chats.
struct ChatCapture: Codable, Equatable, Identifiable, Sendable {
    enum Speaker: String, Codable, Equatable, Sendable {
        case them, me, unknown
    }

    struct Line: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        var speaker: Speaker
        var text: String
        // Optional for handoffs written before the size warning was added.
        fileprivate(set) var shortened: Bool?

        init(speaker: Speaker, text: String) {
            id = UUID()
            self.speaker = speaker
            self.text = text
        }
    }

    // A real Share extension round trip, never an app-side timer or a filename.
    // OCR may wrap a line, omit punctuation or misread the winking emoji.
    static let practiceMessages = ["are we still on for 7?", "yes! where again?",
                                   "the place near the station", "bring the thing 😉"]
    enum PracticeMatch { case complete, incomplete, unrelated }

    static func practiceMatch(_ rows: [String]) -> PracticeMatch {
        func words(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let screen = words(rows.joined())
        if screen.contains(words("A practice chat" + practiceMessages.joined())) { return .complete }

        // A scrolled screen may show only the bottom of the exercise. Require
        // setup UI and multiple distinct sample lines before blocking a chat.
        let hasGuide = ["A practice chat", "Take a screenshot now", "Waiting for the practice chat"]
            .contains { screen.contains(words($0)) }
        guard hasGuide else { return .unrelated }
        let matches = practiceMessages.filter { screen.contains(words($0)) }
        return matches.count >= 2 ? .incomplete : .unrelated
    }

    static func isPracticeScreen(_ rows: [String]) -> Bool {
        practiceMatch(rows) == .complete
    }

    var isPracticeShare: Bool {
        title == "A practice chat" && lines.map(\.text) == Self.practiceMessages
    }

    static let lifetime: TimeInterval = 10 * 60
    static let maxLines = 24
    static let maxLineLength = 600

    let id: UUID
    private(set) var title: String?
    let capturedAt: Date
    var lines: [Line]
    private(set) var omittedEarlier: Int?

    // A missing value (including older handoffs) always requires review.
    private struct Review: Codable, Equatable, Sendable {
        var eligible: Bool
        let excludedLines: Bool
        // IDs of retained lines only. Nil on older handoffs with unknown gaps.
        var afterGap: Set<UUID>?
    }
    private var review: Review?

    init(title: String?, lines: [Line], capturedAt: Date = Date(), clearSharedScreen: Bool = false) {
        id = UUID()
        self.title = Self.cleanTitle(title)
        self.capturedAt = capturedAt
        let nonempty = lines.compactMap { line -> Line? in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            var bounded = Line(speaker: line.speaker, text: String(text.prefix(Self.maxLineLength)))
            if line.shortened == true || text.count > Self.maxLineLength {
                // A missing ending can reverse the meaning. Start excluded.
                bounded.shortened = true
                bounded.speaker = .unknown
            }
            return bounded
        }
        self.lines = Array(nonempty.suffix(Self.maxLines))
        if nonempty.count > Self.maxLines { omittedEarlier = nonempty.count - Self.maxLines }
        guard clearSharedScreen else { return }
        // Decide by default, never ask: leave out lines with no clear sender,
        // cut-off messages and anything with a code or link. Left-out text is
        // never sent. The companion can still review and change the result.
        let unclear = Set(self.lines.filter {
            $0.speaker == .unknown || $0.shortened == true ||
                ($0.text.rangeOfCharacter(from: .letters) != nil && !ClipboardFilter.allows($0.text))
        }.map(\.id))
        if unclear.isEmpty, omittedEarlier == nil {
            review = Review(eligible: true, excludedLines: false)
            return
        }
        // The newest message is what gets answered. Never skip past it.
        guard let newest = self.lines.last, !unclear.contains(newest.id) else { return }
        let gaps = breaks(excluding: unclear)
        let kept = self.lines.filter { !unclear.contains($0.id) }
        guard kept.last?.speaker == .them, kept.contains(where: { $0.speaker == .me }) else { return }
        self.lines = kept
        review = Review(eligible: true, excludedLines: true, afterGap: gaps)
    }

    private var hasShortenedLines: Bool { lines.contains { $0.shortened == true } }
    // Earlier messages beyond the limit are only older context.
    private var withinSizeLimits: Bool { !hasShortenedLines }

    var sizeNotice: String? {
        var notices: [String] = []
        if let n = omittedEarlier, n > 0 {
            notices.append(n == 1 ? "One earlier message was left out." : "\(n) earlier messages were left out.")
        }
        if hasShortenedLines {
            notices.append("Only the first \(Self.maxLineLength) characters of each long message are available. Check the original before replying.")
        }
        return notices.isEmpty ? nil : notices.joined(separator: " ")
    }

    var needsQuestion: Bool {
        ChatThread.needsQuestion(thread.turns)
    }

    /// Match the last incoming message used for reply suggestions. Excluded
    /// rows must never reappear in the prompt, even after swapping speakers.
    var replyPrompt: String? {
        guard let incoming = lines.last(where: { $0.speaker == .them }),
              !incoming.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let run = thread.incomingText else { return nil }
        let preview = run.split(whereSeparator: \.isNewline).joined(separator: " ")
        if needsQuestion { return String(localized: "What were they answering when they said “\(preview)”?", table: "Shared") }
        if lines.last(where: { $0.speaker != .unknown })?.speaker == .me {
            return String(localized: "You wrote last. They said “\(preview)”", table: "Shared")
        }
        return String(localized: "Reply to “\(preview)”", table: "Shared")
    }

    /// Eligibility only. The keyboard must independently check permission, context and freshness.
    var canSuggestAutomatically: Bool {
        guard review?.eligible == true, withinSizeLimits, !needsQuestion, lines.last?.speaker == .them,
              lines.allSatisfy({ $0.speaker != .unknown && ClipboardFilter.allows($0.text) }) else { return false }
        let rows = lines.flatMap { $0.text.components(separatedBy: .newlines) }
        return rows.allSatisfy(ClipboardFilter.allows) && ClipboardFilter.allows(rows.joined(separator: " "))
    }

    private static func cleanTitle(_ raw: String?) -> String? {
        let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : String(name.prefix(80))
    }

    // Carry a break forward if the first line after an earlier exclusion
    // is also removed. Do not retain the text or IDs of discarded lines.
    private func breaks(excluding ids: Set<UUID>) -> Set<UUID> {
        let prior = review?.afterGap ?? []
        let unknownGaps = review?.excludedLines == true && review?.afterGap == nil
        var result = Set<UUID>()
        var interrupted = false
        for line in lines {
            if ids.contains(line.id) {
                interrupted = true
                continue
            }
            if unknownGaps || interrupted || prior.contains(line.id) { result.insert(line.id) }
            interrupted = false
        }
        return result
    }

    /// Review strips excluded text before handoff. Preserve gaps as metadata so
    /// that two messages around an omission can't establish an archive match.
    func reviewedForKeyboard(titled name: String? = nil) throws -> Self {
        var checked = self
        if let name { checked.title = Self.cleanTitle(name) }
        checked.lines.removeAll { $0.speaker == .unknown }
        var remaining = ChatThread.maxContextLength
        for index in checked.lines.indices {
            let text = checked.lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw TranslateIssue("Edit or exclude the empty message.") }
            guard text.count <= Self.maxLineLength else {
                throw TranslateIssue("Shorten each message to \(Self.maxLineLength) characters or fewer.")
            }
            if let issue = ChatThread.messageIssue(text) { throw TranslateIssue(issue) }
            remaining -= text.unicodeScalars.count
            guard remaining >= 0 else {
                throw TranslateIssue("Shorten or exclude a message so the entire reviewed exchange fits.")
            }
            checked.lines[index].text = text
        }
        guard checked.lines.contains(where: { $0.speaker == .them }) else {
            throw TranslateIssue("Choose at least one message from them to reply to.")
        }
        let removed = Set(lines.filter { $0.speaker == .unknown }.map(\.id))
        checked.review = Review(eligible: withinSizeLimits, excludedLines: hasGaps,
                                afterGap: hasGaps ? breaks(excluding: removed) : nil)
        return checked
    }

    /// Never put removed text in the inbox. Gaps prevent the remaining
    /// messages from establishing a false match with saved history.
    func forShare(excluding ids: Set<UUID>, allowAutomatic: Bool, includeTitle: Bool = true) throws -> Self {
        var copy = self
        if !ids.isEmpty {
            copy.lines.removeAll { ids.contains($0.id) }
            guard !copy.lines.isEmpty else { throw TranslateIssue("Choose at least one message.") }
            copy.review = Review(eligible: false, excludedLines: true, afterGap: breaks(excluding: ids))
        }
        if !includeTitle { copy.title = nil }
        return allowAutomatic && includeTitle && copy.canSuggestAutomatically ? copy : copy.requiringReview()
    }

    /// Opening a text field in the companion can invoke our own keyboard.
    /// Suspend automatic use of the original while the user corrects it.
    func requiringReview() -> Self {
        var copy = self
        copy.review?.eligible = false
        return copy
    }

    fileprivate var hasGaps: Bool {
        review?.excludedLines == true || lines.contains { $0.speaker == .unknown || $0.shortened == true }
    }

    mutating func swapSpeakers() {
        for index in lines.indices {
            switch lines[index].speaker {
            case .them: lines[index].speaker = .me
            case .me: lines[index].speaker = .them
            case .unknown: break
            }
        }
    }

    func isFresh(now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(capturedAt)
        return (0...Self.lifetime).contains(age)
    }

    /// The app and keyboard use the same capture ID, so a second Keep cannot
    /// duplicate the conversation or overwrite a saved version with other speakers.
    func conversationToKeep(named label: String? = nil) -> SavedChat? {
        let name = (label ?? title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, lines.contains(where: { $0.speaker == .them }) else { return nil }
        return SavedChat(id: id, name: String(name.prefix(80)), thread: thread)
    }

    var thread: ChatThread {
        var thread = ChatThread()
        let excluded = Set(lines.filter { $0.speaker == .unknown }.map(\.id))
        let detached = breaks(excluding: excluded)
        var previousIncoming = false
        for line in lines {
            let speaker: Turn.Speaker
            switch line.speaker {
            case .them: speaker = .them
            case .me: speaker = .me
            case .unknown: continue
            }
            thread.add(speaker, line.text, language: nil, now: capturedAt, deduplicate: false,
                       followsIncoming: previousIncoming && line.shortened != true, gapBefore: detached.contains(line.id))
            previousIncoming = speaker == .them && line.shortened != true
        }
        return thread
    }
}

struct CaptureContinuation {
    enum Outcome: Equatable {
        case extended(added: Int)
        case alreadyIncluded
        case noReliableOverlap
    }

    let thread: ChatThread
    let outcome: Outcome

    static func build(archive: ChatThread, capture: ChatCapture) -> CaptureContinuation {
        let visible = capture.thread
        // An unknown row leaves a gap. It can be omitted from this request, but the
        // surrounding messages cannot establish an ordered, attributable archive update.
        let match = !capture.hasGaps && visible.turns.count == capture.lines.count
            ? findMatch(in: archive, visible: visible.turns.map(Anchor.init))
            : nil
        switch match {
        case let .contained(end):
            return CaptureContinuation(thread: archive.prefix(end), outcome: .alreadyIncluded)
        case let .tail(overlap):
            let added = visible.turns.dropFirst(overlap)
            return CaptureContinuation(thread: combining(archive, added), outcome: .extended(added: added.count))
        case nil:
            return CaptureContinuation(thread: combining(archive, visible.turns[...]), outcome: .noReliableOverlap)
        }
    }

    static func suggestedChat(for capture: ChatCapture, among chats: [SavedChat]) -> UUID? {
        let visible = capture.thread.turns.map(Anchor.init)
        guard !capture.hasGaps, visible.count == capture.lines.count else { return nil }
        let matches = chats.filter { findMatch(in: $0.thread, visible: visible) != nil }
        guard matches.count == 1, let match = matches.first else { return nil }
        guard let title = capture.title, normalized(title) == normalized(match.name) else { return nil }
        return match.id
    }

    static func hasUniqueName(_ candidate: SavedChat, among chats: [SavedChat]) -> Bool {
        let name = normalized(candidate.name)
        return !chats.contains { $0.id != candidate.id && normalized($0.name) == name }
    }

    private enum Match {
        case contained(end: Int)
        case tail(overlap: Int)
    }

    private struct Anchor: Equatable {
        let speaker: Turn.Speaker
        let text: String

        init(_ turn: Turn) {
            speaker = turn.speaker
            text = CaptureContinuation.normalized(turn.text)
        }

        var words: [Substring] { text.split { !$0.isLetter && !$0.isNumber } }

        var isSubstantive: Bool {
            let words = words
            let phrase = words.joined(separator: " ").folding(options: .diacriticInsensitive, locale: nil)
            return words.count >= 2 && words.contains { $0.count >= 4 }
                && words.reduce(0) { $0 + $1.count } >= 12
                && !CaptureContinuation.stockPhrases.contains(phrase)
        }
    }

    private static let stockPhrases: Set<String> = [
        "how are you", "how are you doing", "what are you doing", "what are you looking for", "where are you from",
        "nice to meet you", "are you free tonight", "send me a picture", "hola como estas", "como te va",
        "que haces aqui", "que estas buscando", "de donde eres", "mucho gusto", "salut comment ca va",
        "qu est ce que tu cherches"
    ]

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "…", with: "...")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func findMatch(in archive: ChatThread, visible: [Anchor]) -> Match? {
        let history = archive.turns.map(Anchor.init)
        guard hasEvidence(visible[...]), history.count >= 2 else { return nil }

        // On an earlier screenshot, use only history through the visible messages.
        let contained = occurrenceStarts(of: visible[...], in: history)
        if contained.count > 1 { return nil }
        if let start = contained.first {
            let end = start + visible.count
            guard !archive.turns[start..<end].dropFirst().contains(where: { $0.gapBefore == true }) else { return nil }
            return .contained(end: end)
        }

        let longestOverlap = min(history.count, visible.count - 1)
        guard longestOverlap >= 2 else { return nil }
        let matchingCounts = (2...longestOverlap).filter { count in
            let prefix = visible.prefix(count)
            return prefix.elementsEqual(history.suffix(count)) && hasEvidence(prefix)
        }
        guard matchingCounts.count == 1, let count = matchingCounts.first else { return nil }
        let prefix = visible.prefix(count)
        guard !archive.turns.suffix(count).dropFirst().contains(where: { $0.gapBefore == true }),
              occurrenceStarts(of: prefix, in: history).count == 1,
              occurrenceStarts(of: prefix, in: visible).count == 1 else { return nil }
        return .tail(overlap: count)
    }

    private static func hasEvidence(_ anchors: ArraySlice<Anchor>) -> Bool {
        let distinct = Set(anchors.map { $0.words.joined(separator: " ") }.filter { !$0.isEmpty })
        return distinct.count >= 2 && anchors.contains(where: \.isSubstantive)
    }

    private static func occurrenceStarts(of sequence: ArraySlice<Anchor>, in anchors: [Anchor]) -> [Int] {
        guard sequence.count <= anchors.count else { return [] }
        return (0...(anchors.count - sequence.count)).filter { start in
            sequence.elementsEqual(anchors[start..<(start + sequence.count)])
        }
    }

    private static func combining(_ archive: ChatThread, _ visible: ArraySlice<Turn>) -> ChatThread {
        var thread = archive
        for turn in visible {
            thread.add(turn.speaker, turn.text, language: turn.language, now: turn.at, deduplicate: false,
                       followsIncoming: turn.followsIncoming == true, gapBefore: turn.gapBefore == true)
        }
        return thread
    }
}

/// Holds one short-lived capture in the same device-only Keychain group as the app and keyboard.
enum ChatCaptureInbox {
    private struct Slot: Codable {
        let capturedAt: Date
        let capture: ChatCapture?
    }

    private static let service = "Smart Translate Captures"
    private static let account = "latest-chat-screen-v1"

    static func publish(_ capture: ChatCapture) throws {
        let now = Date()
        guard capture.isFresh(now: now), !capture.lines.isEmpty else {
            throw TranslateIssue("Capture a fresh screenshot with visible chat messages.")
        }
        let next = Slot(capturedAt: capture.capturedAt, capture: capture)
        for _ in 0..<4 {
            guard let current = try read() else {
                if try Vault.insertRevisioned(next, account: account, service: service) { return }
                continue
            }
            // A slower OCR job cannot replace a newer capture, even if the newer one was just used.
            if current.value.capturedAt >= capture.capturedAt, current.value.capturedAt <= now {
                throw TranslateIssue("A newer screenshot is already available. Capture again to use this screen.")
            }
            if try replace(next, revision: current.revision) { return }
        }
        throw TranslateIssue("The keyboard’s capture is being updated. Try capturing again.")
    }

    static func latest(now: Date = Date()) throws -> ChatCapture? {
        guard let current = try read(), let capture = current.value.capture else { return nil }
        guard capture.isFresh(now: now) else {
            _ = try replace(Slot(capturedAt: capture.capturedAt, capture: nil), revision: current.revision)
            return nil
        }
        return capture
    }

    /// Replace the reviewed speakers without overwriting a newer or already-used capture.
    static func updateReview(_ capture: ChatCapture, replacing expected: ChatCapture, now: Date = Date()) throws {
        guard capture.id == expected.id, capture.capturedAt == expected.capturedAt, capture.isFresh(now: now),
              let current = try read(), current.value.capture == expected,
              try replace(Slot(capturedAt: capture.capturedAt, capture: capture), revision: current.revision) else {
            throw TranslateIssue("This screenshot changed or expired. Open the latest capture and review it again.")
        }
    }

    /// Confirms and clears exactly the preview the user selected. A newer capture stays available.
    static func consume(_ capture: ChatCapture, now: Date = Date()) throws -> Bool {
        try clear(capture, now: now) != nil
    }

    private static func clear(_ capture: ChatCapture, now: Date) throws -> Data? {
        guard capture.isFresh(now: now), let current = try read(),
              current.value.capture == capture else { return nil }
        let empty = Slot(capturedAt: capture.capturedAt, capture: nil)
        return try Vault.replaceReturningRevision(empty, account: account, service: service,
                                                  revision: current.revision)
    }

    /// Held in memory only for the lifetime of a one-off screenshot reply.
    /// No image, excluded messages or saved conversation goes back into review.
    struct Recheck {
        let id = UUID()
        fileprivate let screen: ChatCapture
        fileprivate let revision: Data
        fileprivate let context: Vault.CaptureContext

        func reopen(now: Date = Date()) throws -> Bool {
            guard screen.isFresh(now: now) else { return false }
            return try context.withCurrent {
                // Even a new share that was already discarded changes the revision.
                try replace(Slot(capturedAt: screen.capturedAt, capture: screen), revision: revision)
            }
        }
    }

    static func consumeForReply(_ capture: ChatCapture, now: Date = Date()) throws -> Recheck? {
        let screen = try capture.reviewedForKeyboard().requiringReview()
        let context = try Vault.captureContext()
        return try context.withCurrent {
            guard let revision = try clear(capture, now: now) else { return nil }
            return Recheck(screen: screen, revision: revision, context: context)
        }
    }

    private static func read() throws -> (value: Slot, revision: Data)? {
        try Vault.loadRevisioned(Slot.self, account: account, service: service)
    }

    private static func replace(_ slot: Slot, revision: Data) throws -> Bool {
        try Vault.replaceRevisioned(slot, account: account, service: service, revision: revision)
    }
}
