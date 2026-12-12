import Foundation
import Combine

/// The translation or reply request currently visible in the app or keyboard.
@MainActor
final class Conversation: ObservableObject {
    @Published private(set) var source = ""
    @Published private(set) var origin = InputOrigin.writing
    @Published private(set) var direction: Direction?
    @Published private(set) var translation = ""
    @Published private(set) var translating = false
    @Published private(set) var coaching: Coaching?
    @Published private(set) var practice: KeyboardPracticeSample?
    @Published private(set) var thinking = false
    @Published private(set) var replyLanguage = ChatLanguage.en
    @Published var error: String?
    @Published var coachError: String?

    private let makeClient: (Preferences) -> AIClient
    private var job: Task<Void, Never>?
    @Published private(set) var retryBlocked = false
    @Published private(set) var translationRetryID: UUID?
    private var failedClient: AIClient?
    // Reuse only the approved context for this result, never re-read the clipboard or append history.
    private var request: ((Bool, String?) async throws -> Coaching)?
    @Published private(set) var replyContext: AIClient.ReplyContext?
    @Published private(set) var replyIntent: String?
    var canRetry: Bool { request != nil && !thinking && coaching == nil && !retryBlocked }
    private let metrics: LocalMetrics.Store
    private var eligibleForMetrics = false
    private var offered: LocalMetrics.Ticket?
    private var insertion: LocalMetrics.Ticket?
    // Keep only the last successful set during a revision. It can express
    // the opposite of the new direction, so restoring it must be explicit.
    private struct PreviousReplies {
        let id = UUID()
        let coaching: Coaching
        let intent: String?
        let offered: LocalMetrics.Ticket?
    }
    private var previous: PreviousReplies?
    var previousRepliesID: UUID? {
        guard !thinking, coachError != nil, coaching == nil else { return nil }
        return previous?.id
    }

    init(metrics: LocalMetrics.Store = .keychain, makeClient: @escaping (Preferences) -> AIClient = { AIClient(settings: $0) }) {
        self.metrics = metrics
        self.makeClient = makeClient
    }

    var isBusy: Bool { translating || thinking }
    var finished: Bool { !translating && !translation.isEmpty && error == nil }

    func reset() {
        job?.cancel()
        job = nil
        failedClient = nil
        translationRetryID = nil
        retryBlocked = false
        request = nil
        replyContext = nil
        replyIntent = nil
        previous = nil
        eligibleForMetrics = false
        offered = nil
        source = ""
        origin = .writing
        direction = nil
        translation = ""
        translating = false
        coaching = nil
        practice = nil
        thinking = false
        error = nil
        coachError = nil
    }

    func translateOnly(_ text: String, origin: InputOrigin, with prefs: Preferences,
                       theirs: ChatLanguage? = nil, chatName: String? = nil,
                       direction override: Direction? = nil, polish: Bool = false, completion: ((String) -> Void)? = nil) {
        reset()
        source = text
        self.origin = origin
        let chosen = override ?? prefs.direction(for: text, origin: origin, theirs: theirs)
        direction = chosen
        var client = makeClient(prefs)
        client.voiceChat = chatName
        runTranslation(client, text: text, direction: chosen, polish: polish, completion: completion)
    }

    // Reuse the exact input, direction and account approval of this failed
    // request. A second tap or a later copy (even of the same words) can't
    // reuse an old button. No clipboard access or new reply request.
    func retryIncomingTranslation(_ id: UUID) {
        guard id == translationRetryID, let failedClient, let direction,
              origin == .incoming, error != nil, !isBusy else { return }
        runTranslation(failedClient, text: source, direction: direction, polish: false, completion: nil)
    }

    private func runTranslation(_ client: AIClient, text: String, direction chosen: Direction,
                                polish: Bool, completion: ((String) -> Void)?) {
        failedClient = nil
        translationRetryID = nil
        error = nil
        translating = true
        job = Task {
            do {
                try Task.checkCancellation()
                if client.settings.liveRepliesAvailable, text.unicodeScalars.count <= 6000, text.hasVisibleText {
                    _ = LocalMetrics.Ticket(.translation, store: metrics)
                }
                let result = try await client.translate(text, direction: chosen, polish: polish) { partial in
                    await MainActor.run { if !Task.isCancelled { self.translation = partial } }
                }
                try Task.checkCancellation()
                translation = result
                translating = false
                completion?(result)
            } catch {
                guard !Task.isCancelled else { return }
                translation = ""
                translating = false
                self.error = error.localizedDescription
                if origin == .incoming, !polish, (error as? TranslateIssue)?.retryable != false {
                    failedClient = client
                    translationRetryID = UUID()
                }
            }
        }
    }

    private func shouldLeaveHere(_ incoming: String?, primary: ChatLanguage) -> Bool {
        guard let incoming, LanguageDetector.explicitStop(incoming) else { return false }
        coaching = primary == .es
            ? Coaching(read: "Te pide que dejes de escribirle.", nextMove: "Respeta su petición. No hace falta responder.", replies: [])
            : Coaching(read: "They asked you to stop messaging.", nextMove: "Respect their request and leave it here.", replies: [])
        return true
    }

    static let missingQuestion = "What were they answering? Add the earlier exchange."

    /// Use the latest pasted message, a deliberately selected history, or both.
    func reply(to incoming: String?, using history: ChatThread? = nil, with prefs: Preferences,
               unstitchedScreenTurns: Int? = nil, thinkFirst: Bool? = nil, savedChat: SavedChat? = nil,
               copyObserved: ContinuousClock.Instant? = nil) {
        let started = ContinuousClock.now
        reset()
        origin = .incoming
        let trimmed = incoming?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        source = trimmed
        guard trimmed.count <= 6_000 else {
            coachError = "Paste a message up to 6,000 characters."
            return
        }
        let thread = history ?? ChatThread()
        guard !thread.isEmpty || !trimmed.isEmpty else {
            coachError = AIClient.missingContext
            return
        }
        let theirs = thread.languageForReply
        replyLanguage = trimmed.isEmpty ? (theirs ?? prefs.primary)
            : prefs.direction(for: trimmed, origin: .incoming, theirs: theirs).from
        let language = replyLanguage
        let latest = trimmed.isEmpty ? nil : trimmed
        let target = latest ?? thread.turns.last(where: { $0.speaker == .them })?.text
        // Check the line shown above the keys before applying either history limit.
        guard !shouldLeaveHere(target, primary: prefs.primary) else { return }
        let context = AIClient.ReplyContext(thread, language: language, latest: latest,
                                            screenTurns: unstitchedScreenTurns)
        if target != nil && !context.turns.contains(where: { $0.speaker == .them }) {
            coachError = "Their message didn’t fit. Copy it or share a shorter exchange."
            retryBlocked = true
            return
        }
        replyContext = context
        // Only the final approved turns count. Exclusions, trimming or
        // deduplicating a paste may have left just the acknowledgement.
        if context.turns.count == 1, let answer = context.turns.first,
           answer.speaker == .them, LanguageDetector.needsEarlierMessage(answer.text) {
            coachError = Self.missingQuestion
            return
        }
        var client = makeClient(prefs)
        client.voiceChat = savedChat?.name
        client.learned = savedChat?.wording ?? []
        request = { [client] guidance, intent in
            var client = client
            client.replyIntent = intent
            return try await client.coaching(context, language: language, thinkFirst: thinkFirst, guidance: guidance)
        }
        eligibleForMetrics = prefs.liveRepliesAvailable
        runReply(guidance: false, started: started, copyObserved: copyObserved)
    }

    /// Readdress only facts explicitly selected for another audience. No archive,
    /// saved wording, account biography, contact label or developer voice bank.
    func draftGroupRequest(from facts: ChatThread, with prefs: Preferences) {
        reset()
        guard !facts.isEmpty else { return }
        var neutral = prefs
        neutral.mode = .conversation
        neutral.myTexts = ""
        neutral.aboutMe = ""
        let language = facts.languageForReply ?? prefs.primary
        replyLanguage = language
        let context = AIClient.ReplyContext(facts, language: language)
        guard context.omitted == 0 else {
            coachError = "Choose fewer details so every selected message fits."
            return
        }
        replyContext = context
        guard !shouldLeaveHere(context.turns.last(where: { $0.speaker == .them })?.text, primary: prefs.primary) else { return }
        var client = makeClient(neutral)
        client.voice = nil
        client.voiceChat = nil
        client.learned = []
        client.replyIntent = "Write a standalone request to a different group using only the selected facts. "
            + "Ask for responses in the group. Preserve the latest corrected day, start and end times and location. "
            + "Do not identify anyone, explain private reasons or mention the source conversation. "
            + "Do not answer the original sender or assume I am the person involved."
        request = { [client] _, _ in
            try await client.coaching(context, language: language, thinkFirst: false, guidance: false)
        }
        eligibleForMetrics = prefs.liveRepliesAvailable
        runReply(guidance: false)
    }

    func rehearse(_ sample: KeyboardPracticeSample) {
        reset()
        practice = sample
        origin = .incoming
        source = sample.message
        replyLanguage = sample == .spanish ? .es : .en
        coaching = sample.coaching
    }

    func refine(_ direction: String) {
        let cleaned = direction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !thinking, request != nil, let coaching, !coaching.replies.isEmpty,
              (1...600).contains(cleaned.unicodeScalars.count) else { return }
        previous = PreviousReplies(coaching: coaching, intent: replyIntent, offered: offered)
        replyIntent = cleaned
        self.coaching = nil
        offered = nil
        runReply(guidance: false)
    }

    func restoreReplies(_ id: UUID) {
        guard id == previousRepliesID, let previous else { return }
        self.previous = nil
        coachError = nil
        retryBlocked = false
        replyIntent = previous.intent
        offered = previous.offered
        coaching = previous.coaching
    }

    func retryApprovedContext() {
        guard canRetry else { return }
        runReply(guidance: false)
    }

    func requestGuidance() {
        guard let coaching, !coaching.replies.isEmpty else { return }
        runReply(guidance: true)
    }

    /// Called only when the keyboard inserts a live reply. A cleared field
    /// tells us nothing about whether the user sent it.
    func recordInsertion() {
        guard var ticket = offered else { return }
        ticket.append(.insertion)
        insertion = ticket
        offered = nil
    }

    /// Only call for a deliberate key edit in the same compose field.
    func recordEdit() {
        insertion?.append(.edit)
        discardInsertion()
    }

    func discardInsertion() { insertion = nil }

    func recordDismissal() {
        offered?.append(.dismissal)
        offered = nil
    }

    private func runReply(guidance: Bool, started: ContinuousClock.Instant = .now,
                          copyObserved: ContinuousClock.Instant? = nil) {
        guard !thinking, let request else { return }
        thinking = true
        retryBlocked = false
        coachError = nil
        job = Task {
            do {
                try Task.checkCancellation()
                var ticket = eligibleForMetrics ? LocalMetrics.Ticket(guidance ? .guidance : .reply, store: metrics) : nil
                let result = try await request(guidance, replyIntent)
                try Task.checkCancellation()
                previous = nil
                coaching = result
                if result.replies.isEmpty {
                    offered = nil
                } else if !guidance {
                    let ready = ContinuousClock.now
                    ticket?.append(.ready(started.duration(to: ready), automatic: copyObserved?.duration(to: ready)))
                    offered = ticket
                }
            } catch {
                guard !Task.isCancelled else { return }
                retryBlocked = (error as? TranslateIssue)?.retryable == false
                coachError = error.localizedDescription
            }
            if !Task.isCancelled { thinking = false }
        }
    }
}

extension ChatThread {
    /// A saved import may contain text and senders without language tags.
    var languageForReply: ChatLanguage? {
        for turn in turns.reversed() where turn.speaker == .them {
            if let language = turn.language ?? LanguageDetector.confidentLanguage(in: turn.text) { return language }
        }
        return nil
    }
}

/// A single opt-in record in this device's shared Keychain. No event log,
/// message content, contact information, language, model IDs or timestamps.
/// Counts are logical attempts, including failed network calls. A custom
/// planner + writer still represents one attempt to get reply suggestions.
struct LocalMetrics: Codable, Sendable {
    // Invalidate in-flight work on reset or a new opt-in. Never sent anywhere.
    private let generation: UUID
    private(set) var replyRequests = 0
    private(set) var guidanceRequests = 0
    private(set) var translationRequests = 0
    private(set) var usableReplies = 0
    private(set) var inserted = 0
    private(set) var edited = 0
    private(set) var dismissed = 0
    private var totalSeconds = 0.0
    // Optional for existing aggregate-v1 records. No per-copy durations or timestamps.
    private(set) var automaticTiming: AutomaticTiming?

    struct AutomaticTiming: Codable, Sendable {
        // Persist counts only. Keep the bucket order stable across releases.
        private static let milliseconds = [500, 1000, 1500, 2000, 2500, 3000, 4000, 5000, 7500, 10000, 15000, 30000]
        private(set) var buckets = Array(repeating: 0, count: milliseconds.count + 1)
        var count: Int { buckets.reduce(0, +) }
        var withinTwoSeconds: Int { buckets.prefix(4).reduce(0, +) }

        mutating func record(_ delay: Duration) {
            guard delay >= .zero, buckets.count == Self.milliseconds.count + 1 else { return }
            let slot = Self.milliseconds.firstIndex { delay <= .milliseconds($0) } ?? Self.milliseconds.count
            buckets[slot] += 1
        }

        // Nearest rank, rounded up to a known boundary. Do not imply exact percentiles.
        func percentile(_ percent: Int) -> String? {
            guard count >= 20, (1...100).contains(percent) else { return nil }
            let rank = (count * percent + 99) / 100
            var cumulative = 0
            for (bound, n) in zip(Self.milliseconds, buckets) {
                cumulative += n
                if cumulative >= rank { return String(format: "≤ %g s", Double(bound) / 1000) }
            }
            return "> 30 s"
        }
    }

    init() { generation = UUID() }

    /// Initial reply request to first available suggestions. This excludes the
    /// host app’s clipboard delay, guidance requests and no-reply decisions.
    var averageReplySeconds: Double? {
        usableReplies == 0 ? nil : totalSeconds / Double(usableReplies)
    }

    var requestsPerInsertion: Double? {
        inserted == 0 ? nil : (Double(replyRequests) + Double(guidanceRequests) + Double(translationRequests)) / Double(inserted)
    }

    /// Supply measured average costs per operation. This is a scenario estimate,
    /// since requests vary in length and some fail before any provider charge.
    func estimatedCostPerInsertion(reply: Double, guidance: Double, translation: Double) -> Double? {
        guard inserted > 0, [reply, guidance, translation].allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let cost = Double(replyRequests) * reply + Double(guidanceRequests) * guidance + Double(translationRequests) * translation
        return cost / Double(inserted)
    }

    static func load() throws -> Self? { try Store.keychain.read()?.value }
    static func setEnabled(_ enabled: Bool) throws { try Store.keychain.setEnabled(enabled) }
    static func reset() throws { try Store.keychain.reset() }

    enum Event: Sendable {
        case reply, guidance, translation, ready(Duration, automatic: Duration? = nil), insertion, edit, dismissal
    }

    private mutating func record(_ event: Event) {
        switch event {
        case .reply: replyRequests += 1
        case .guidance: guidanceRequests += 1
        case .translation: translationRequests += 1
        case .ready(let elapsed, let automatic):
            if let automatic {
                if automaticTiming == nil { automaticTiming = AutomaticTiming() }
                automaticTiming?.record(automatic)
            }
            let time = elapsed.components
            totalSeconds += Double(time.seconds) + Double(time.attoseconds) / 1e18
            usableReplies += 1
        case .insertion: inserted += 1
        case .edit: edited += 1
        case .dismissal: dismissed += 1
        }
    }

    struct Store: Sendable {
        var read: @Sendable () throws -> (value: LocalMetrics, revision: Data)?
        var insert: @Sendable (LocalMetrics) throws -> Void
        var replace: @Sendable (LocalMetrics, Data) throws -> Bool
        var remove: @Sendable () throws -> Void

        private static let service = "NextBubble Local Diagnostics"
        private static let account = "aggregate-v1"
        static let keychain = Store(
            read: { try Vault.loadRevisioned(LocalMetrics.self, account: account, service: service) },
            insert: { _ = try Vault.insertRevisioned($0, account: account, service: service) },
            replace: { try Vault.replaceRevisioned($0, account: account, service: service, revision: $1) },
            remove: { try Vault.remove(account: account, service: service) }
        )

        func setEnabled(_ enabled: Bool) throws {
            if enabled { try insert(LocalMetrics()) }
            else { try remove() }
        }

        func reset() throws {
            _ = try update { _ in LocalMetrics() }
        }

        /// Only an explicit opt-in can create a record. Every other write checks
        /// the revision so a concurrent keyboard cannot undo a deletion or reset.
        fileprivate func update(_ change: (LocalMetrics) -> LocalMetrics?) throws -> Bool {
            for _ in 0..<8 {
                guard let current = try read(), let updated = change(current.value) else { return false }
                if try replace(updated, current.revision) { return true }
            }
            throw TranslateIssue("Diagnostics changed. Please try again.")
        }
    }

    /// Check consent up front. Queue writes off the keyboard's main thread in
    /// order, and stop on a storage failure without affecting the conversation.
    struct Ticket: Sendable {
        private let store: Store
        private let generation: UUID
        private(set) var saved: Task<Bool, Never>?

        init?(_ event: Event, store: Store) {
            guard let snapshot = try? store.read()?.value else { return nil }
            self.store = store
            generation = snapshot.generation
            append(event)
        }

        mutating func append(_ event: Event) {
            saved = Task.detached(priority: .utility) { [saved, generation, store] in
                if let saved, !(await saved.value) { return false }
                return (try? store.update { current in
                    guard current.generation == generation else { return nil }
                    var result = current
                    result.record(event)
                    return result
                }) ?? false
            }
        }
    }
}
