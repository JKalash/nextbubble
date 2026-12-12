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
    // Reuse only the approved context for this result, never re-read the clipboard or append history.
    private var request: ((Bool) async throws -> Coaching)?
    init(makeClient: @escaping (Preferences) -> AIClient = { AIClient(settings: $0) }) {
        self.makeClient = makeClient
    }

    var isBusy: Bool { translating || thinking }
    var finished: Bool { !translating && !translation.isEmpty && error == nil }

    func reset() {
        job?.cancel()
        job = nil
        request = nil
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
                       theirs: ChatLanguage? = nil, chatName: String? = nil, completion: ((String) -> Void)? = nil) {
        reset()
        source = text
        self.origin = origin
        let chosen = prefs.direction(for: text, origin: origin, theirs: theirs)
        direction = chosen
        translating = true
        var client = makeClient(prefs)
        client.voiceChat = chatName
        job = Task {
            do {
                let result = try await client.translate(text, direction: chosen) { partial in
                    await MainActor.run { if !Task.isCancelled { self.translation = partial } }
                }
                try Task.checkCancellation()
                translation = result
                translating = false
                completion?(result)
            } catch {
                guard !Task.isCancelled else { return }
                translating = false
                self.error = error.localizedDescription
            }
        }
    }

    /// Use the latest pasted message, a deliberately selected history, or both.
    func reply(to incoming: String?, using history: ChatThread? = nil, with prefs: Preferences,
               unstitchedScreenTurns: Int? = nil, thinkFirst: Bool? = nil, savedChat: SavedChat? = nil) {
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
        var client = makeClient(prefs)
        client.voiceChat = savedChat?.name
        client.learned = savedChat?.wording ?? []
        request = { [client] guidance in
            try await client.coaching(for: thread, language: language, latest: trimmed.isEmpty ? nil : trimmed,
                                      unstitchedScreenTurns: unstitchedScreenTurns, thinkFirst: thinkFirst,
                                      guidance: guidance)
        }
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

    func requestGuidance() {
        guard let coaching, !coaching.replies.isEmpty else { return }
        runReply(guidance: true)
    }

    private func runReply(guidance: Bool) {
        guard !thinking, let request else { return }
        thinking = true
        coachError = nil
        job = Task {
            do {
                let result = try await request(guidance)
                try Task.checkCancellation()
                coaching = result
            } catch {
                guard !Task.isCancelled else { return }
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
