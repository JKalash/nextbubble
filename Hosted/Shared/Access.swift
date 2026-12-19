import Foundation
import CryptoKit

extension LiveSession {
    static func current() -> Self? {
        try? Vault.activeSession()
    }

    struct Approval: Equatable {
        let token: String
        let consentID: UUID?
    }

    static var approvedToken: Approval? {
        guard let session = current(), session.consent, session.pendingDeletion != true else { return nil }
        return Approval(token:session.token, consentID:session.consentID)
    }

    /// Only a new sign-in may replace a different login. Refresh and consent
    /// changes must still match the active token at the moment of writing.
    func save() throws { try Vault.putSession(self, replacing: nil) }
    func update() throws { try Vault.putSession(self, replacing: self) }
    func remove() throws { try Vault.removeSession(token: token) }

    // Commit withdrawal and the reminder together, before erasing the profile
    // or making a request. Rotate even if sharing was already off so delayed
    // writes and stale dialogs cannot replace this decision.
    func markingDeletionPending(_ pending: Bool) throws -> Self {
        guard let active = Self.current(), active.host == host,
              active.account.accountID == account.accountID, active.token == token,
              active.consentID == consentID else { throw TranslateIssue(LiveService.signIn) }
        var changed = active
        changed.consent = false
        changed.consentID = UUID()
        changed.pendingDeletion = pending ? true : nil
        try Vault.putSession(changed, replacing: active)
        return changed
    }

    func settingConsent(_ enabled: Bool, pasteboardVersion: Int, automatic: Bool? = nil,
                        now: Date = Date()) throws -> Self {
        guard var current = Self.current(), current.token == token else { throw TranslateIssue(LiveService.signIn) }
        if enabled {
            guard current.pendingDeletion != true else {
                throw TranslateIssue("Review the unconfirmed account deletion before allowing live replies.")
            }
            guard current.consentID == consentID else {
                throw TranslateIssue("Your permissions changed. Check them and try again.")
            }
            try Vault.resetAutomaticBaseline(for: current, version: pasteboardVersion, now: now, automatic: automatic)
        }
        // Withdrawal must never depend on successfully loading unrelated settings.
        let previous = current
        if current.consent != enabled { current.consentID = UUID() }
        current.consent = enabled
        try Vault.putSession(current, replacing: previous)
        return current
    }
}

// These are independent daily limits, shared by every account type.
enum AllowanceKind: String, CaseIterable {
    case reply, translation, guidance

    var label: String {
        switch self {
        case .reply: return "reply requests"
        case .translation: return "language previews"
        case .guidance: return "Think it through"
        }
    }

    var pending: String {
        switch self {
        case .reply: return "Reply request in progress"
        case .translation: return "Language preview in progress"
        case .guidance: return "Think it through request in progress"
        }
    }
}

// Keep renewed proof in memory only. An extension must not overwrite newer
// purchases, consent changes or sign-outs written by the companion.
actor SubscriptionCheck {
    static let shared = SubscriptionCheck { token in
        try await LiveService.call("account", method:"GET", token:token)
    }
    private let fetch: @Sendable (String) async throws -> LiveAccount
    init(fetch: @escaping @Sendable (String) async throws -> LiveAccount) { self.fetch = fetch }

    struct Proof: Sendable {
        fileprivate let owner: UUID
        fileprivate let customer: UUID
        fileprivate let deadline: Date
    }

    private struct Key: Equatable {
        let owner: UUID
        let customer: UUID
        let consent: UUID?
        let login: Data
        let original: Date?
        let expires: Date
    }
    private var last: (Key, Proof)?
    private var denied: (Key, ContinuousClock.Instant, TranslateIssue)?
    private var checking: (Key, UUID, Task<Proof, Error>)?

    func refresh(_ session: LiveSession) async throws -> Proof {
        let account = session.account
        guard let customer = account.billingCustomerID else { throw LiveService.unavailableAI }
        let key = Key(owner:account.accountID, customer:customer, consent:session.consentID,
                      login:Data(SHA256.hash(data:Data(session.token.utf8))),
                      original:account.planDeadline, expires:account.expires)
        if let (prior, proof) = last, prior == key, proof.deadline > Date() { return proof }
        // Match the server cooldown after a missing grant, even when every
        // change to a paused draft would otherwise trigger another lookup.
        if let (prior, until, issue) = denied, prior == key, until > .now { throw issue }
        if let (prior, _, task) = checking, prior == key { return try await task.value }
        let id = UUID()
        let token = session.token
        let task = Task { [fetch] in
            let current = try await fetch(token)
            guard current.accountID == key.owner, current.billingCustomerID == customer,
                  current.proRequired == true else { throw LiveService.unavailableAI }
            // An unresolved renewal is not a denial. Share its retry action
            // across both tools without uploading a draft or polling on edits.
            if current.billingVerificationPending == true {
                let issue = LiveService.pendingAccess
                if checking?.1 == id { denied = (key, .now.advanced(by:.seconds(15)), issue) }
                throw issue
            }
            guard current.paid, let deadline = current.planDeadline, deadline > Date() else {
                throw LiveService.unavailableAI
            }
            return Proof(owner:key.owner, customer:customer, deadline:min(deadline,key.expires))
        }
        checking = (key,id,task)
        defer { if checking?.1 == id { checking = nil } }
        do {
            let proof = try await task.value
            if checking?.1 == id { last = (key,proof); denied = nil }
            return proof
        } catch {
            if checking?.1 == id, (error as? TranslateIssue)?.retryable == false {
                denied = (key, .now.advanced(by:.seconds(15)), LiveService.unavailableAI)
            }
            throw error
        }
    }
}

enum LiveService {
    static let host = Vault.host
    static var privacy: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "NBPRIVACY_URL") as? String,
              let url = URL(string: raw), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
    static var ready: Bool {
        host.contains(".") && host.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }
            && privacy != nil
    }
    static let signIn = "Open NextBubble to sign in and allow live replies."

    static func request(_ path: String, method: String = "POST", data: [String: Any]? = nil,
                        token: String? = nil) throws -> URLRequest {
        guard ready, let url = URL(string: "https://\(host)/v1/\(path)") else {
            throw TranslateIssue("This build isn’t connected yet. You can still type and use the offline samples.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let data { request.httpBody = try JSONSerialization.data(withJSONObject: data) }
        return request
    }

    private static let allowanceKey = "NextBubble.allowanceKind"

    fileprivate static var pendingAccess: TranslateIssue {
        TranslateIssue("Couldn’t check your allowance. Try again shortly or open NextBubble.",
                       compactMessage: "Access check delayed. Retry shortly.")
    }

    fileprivate static var unavailableAI: TranslateIssue {
        TranslateIssue("Open NextBubble to check AI access. You can still type.", retryable: false,
                       compactMessage: "Check AI access in NextBubble.")
    }

    fileprivate static func assist(_ data: [String: Any], using approved: LiveSession.Approval?, proof: SubscriptionCheck.Proof?) throws -> URLRequest {
        guard let approved, approved == LiveSession.approvedToken else { throw TranslateIssue(signIn) }
        // Avoid building an assist body for a known inactive account. A fresh
        // server reservation still checks revocations and verification age.
        guard let session = LiveSession.current(), session.token == approved.token,
              session.consentID == approved.consentID, session.consent, session.pendingDeletion != true
        else { throw TranslateIssue(signIn) }
        let account = session.account
        if account.proRequired == true {
            guard account.paid || account.billingVerificationPending == true else { throw unavailableAI }
            if (account.planDeadline ?? .distantPast) <= Date() {
                guard let proof, proof.owner == account.accountID,
                      proof.customer == account.billingCustomerID, proof.deadline > Date() else {
                    throw unavailableAI
                }
            }
        }
        var result = try request("assist", data: data, token: approved.token)
        result.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key")
        // Preserve the operation on the original request for local error handling.
        // No new HTTP header, shared state or need to read a private message back.
        guard let raw = data["kind"] as? String, let kind = AllowanceKind(rawValue: raw),
              let marked = (result as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return result }
        URLProtocol.setProperty(kind.rawValue, forKey: allowanceKey, in: marked)
        return marked as URLRequest
    }

    static func check(_ response: URLResponse, _ body: Data, request: URLRequest? = nil) throws {
        guard let http = response as? HTTPURLResponse else { throw TranslateIssue("Check your connection.") }
        if (200..<300).contains(http.statusCode) { return }
        let problem = (try? JSONSerialization.jsonObject(with: body)) as? [String:Any]
        let error = problem?["error"] as? String
        let kind = request.flatMap { URLProtocol.property(forKey: allowanceKey, in: $0) as? String }
            .flatMap(AllowanceKind.init(rawValue:))
        switch (http.statusCode, error) {
        case (503, "capacity"):
            // The service uses this for both a full daily beta budget and a burst
            // of simultaneous requests. Say both rather than guess.
            throw TranslateIssue("NextBubble is busy or today’s beta allowance is used up. Try again later.")
        case (400, "invalid_input"):
            // An app newer than the deployed service. Never blame the person's text.
            throw TranslateIssue("NextBubble’s server is being updated. Try again later.", retryable: false)
        case (400, "invalid_json") where request?.url?.path == "/v1/assist":
            throw TranslateIssue("The message couldn’t be read. Copy it again.", retryable: false)
        case (400, "empty_text"):
            throw TranslateIssue("Include visible text in each message and example.", retryable: false)
        case (502, "incomplete"):
            throw TranslateIssue("No complete result came through. Try again.")
        case (502, "repeated_choices"):
            throw TranslateIssue("The replies were too similar. Try again.")
        case (403, "pro_required"):
            throw unavailableAI
        case (503, "allowance_unverified"):
            throw pendingAccess
        case (429, "allowance_pending"):
            let pending = kind?.pending ?? "Another request is still in progress"
            throw TranslateIssue("\(pending). Try again shortly.")
        case (_, "daily_limit"):
            let scope = kind.map { " for " + $0.label } ?? ""
            // The account snapshot may be from a previous day. Use only a
            // fresh deadline from the service that refused this operation.
            if http.statusCode == 429, let raw = problem?["reset"] as? String,
               let date = serviceDate(raw), (0...86400).contains(date.timeIntervalSinceNow) {
                let time = date.formatted(date: .omitted, time: .shortened)
                let compact = kind == .translation ? "Translation limit" : "Daily limit"
                // The keys are bounded by AllowanceKind. Never pass the time or a server
                // message as a format string or include the time in the lookup key.
                func withReset(_ key: String) -> String {
                    NSLocalizedString(key, tableName: "Shared", comment: "")
                        .replacingOccurrences(of: "{time}", with: time)
                }
                throw TranslateIssue(withReset("Daily limit\(scope). Resets at {time}."), retryable: false,
                                     compactMessage: withReset("\(compact) · Resets at {time}"))
            }
            throw TranslateIssue("Daily limit reached\(scope). Open NextBubble to see when it resets.", retryable: false)
        case (_, "verify_purchase"):
            throw TranslateIssue("Couldn’t confirm this purchase for this account. Check your Apple Account and restore purchases.")
        case (_, "apple_sign_in"), (_, "invalid_challenge"):
            throw TranslateIssue("Sign in again with Apple to continue.")
        case (401, _):
            // A late rejection must never log out a newer session.
            if let current = LiveSession.current(),
               request?.value(forHTTPHeaderField: "Authorization") == "Bearer " + current.token {
                try? current.remove()
            }
            throw TranslateIssue(signIn, retryable: false)
        case (429, "slow_down") where ["/v1/challenge", "/v1/sign-in"].contains(request?.url?.path ?? ""):
            throw TranslateIssue("Too many sign-in requests from this network. Try again in a minute.")
        case (429, _): throw TranslateIssue("Give it a few seconds, then try again.")
        case (400, _), (413, _): throw TranslateIssue("Try a shorter message or fewer examples.", retryable: false)
        default: throw TranslateIssue("NextBubble couldn’t finish. Try again shortly.")
        }
    }

    private static func serviceDate(_ raw: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return formatter.date(from: raw)
    }

    // A sleeping beta service may take a minute to start. Never replay a model request.
    private static let signInSession = AIClient.makeSession(timeout: 90, deadline: 100)

    static func call<T: Decodable>(_ path: String, method: String = "POST", data: [String:Any]? = nil,
                                   token: String? = nil) async throws -> T {
        let request = try request(path, method: method, data: data, token: token)
        let session = path == "challenge" ? signInSession : AIClient.defaultSession
        let (body, response) = try await session.data(for: request)
        try check(response,body,request:request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { input in
            let raw = try input.singleValueContainer().decode(String.self)
            guard let date = serviceDate(raw) else { throw TranslateIssue("Couldn’t read the account date.") }
            return date
        }
        return try decoder.decode(T.self,from: body)
    }
}

extension VoicePortrait {
    func audience(for chat: SavedChat?) -> String? {
        guard let choice = chat?.audience, choice.seed == seed,
              contexts?.contains(where: { $0.id == choice.id }) == true else { return nil }
        return choice.id
    }
}

extension AIClient {
    func verifySession() throws {
        guard let approvedSession, approvedSession == LiveSession.approvedToken else {
            throw TranslateIssue("Your session changed. Choose the messages again.")
        }
    }

    // Resolve stale proof with an authenticated, bodyless account read.
    // Re-check the approval and the local examples after any suspension.
    func renewedAccess(using check: SubscriptionCheck = .shared) async throws -> SubscriptionCheck.Proof? {
        try Task.checkCancellation()
        guard let approvedSession, let active = LiveSession.current(),
              active.token == approvedSession.token, active.consentID == approvedSession.consentID,
              active.consent, active.pendingDeletion != true else { throw TranslateIssue(LiveService.signIn) }
        let account = active.account
        guard account.proRequired == true,
              account.paid || account.billingVerificationPending == true,
              (account.planDeadline ?? .distantPast) <= Date() else { return nil }
        let proof = try await check.refresh(active)
        try Task.checkCancellation()
        try verifySession()
        return proof
    }

    func approvedRequest(_ data: Object, proof: SubscriptionCheck.Proof? = nil) throws -> URLRequest {
        // The app may have changed or removed examples while the keyboard
        // was open. Never silently substitute new wording on a retry.
        if let examples = data["examples"] as? [String], !examples.isEmpty {
            guard try Vault.load().myTexts == settings.myTexts else {
                throw TranslateIssue("Your examples changed. Choose the messages again.", retryable: false)
            }
        }
        let keys = ["voicePatterns", "voiceTwins", "voiceLexicon"]
        if previewBubbleprint != nil {
            guard tryBubbleprint, data["kind"] as? String == "translation", data["tryBubbleprint"] as? Bool == true,
                  data["examples"] == nil, data["personal"] == nil, data["styleHints"] == nil else {
                throw TranslateIssue("Your examples changed. Choose the messages again.", retryable: false)
            }
        }
        if keys.contains(where: { data[$0] != nil }) {
            // Recompute the exact selection after any asynchronous renewal.
            // A forgotten pattern or a cleared twin must invalidate a pending request.
            let turns = data["history"] as? [[String:Any]]
            let text = data["text"] as? String ?? turns?.suffix(4).compactMap { $0["text"] as? String }.joined(separator: " ") ?? ""
            let mixed = data["mixed"] as? Bool ?? (data["polish"] as? Bool == true && LanguageDetector.usesArabiziSpelling(text))
            var current = data
            addStyle(to: &current, mixed: mixed, text: text)
            guard keys.allSatisfy({ (current[$0] as? [String]) == (data[$0] as? [String]) }) else {
                throw TranslateIssue("Your examples changed. Choose the messages again.", retryable: false)
            }
        }
        if let approvedChat, previewBubbleprint == nil,
           data["history"] != nil || (data["personal"] as? [String])?.isEmpty == false ||
           (approvedChat.audience != nil && keys.contains(where: { data[$0] != nil })) {
            guard try SavedChatStore.keychain.load(id: approvedChat.id) == approvedChat else {
                throw TranslateIssue("Saved chat changed. Choose it again.", retryable: false)
            }
        }
        return try LiveService.assist(data, using: approvedSession, proof:proof)
    }

    func addStyle(to input: inout Object, language: ChatLanguage? = nil, mixed: Bool = false, text: String = "", previewReply: Bool = false) {
        for key in ["voicePatterns", "voiceTwins", "voiceLexicon", "styleHints"] {
            input.removeValue(forKey: key)
        }
        if var preview = previewBubbleprint {
            let allowedTranslation = input["kind"] as? String == "translation" && input["tryBubbleprint"] as? Bool == true
            let allowedReply = previewReply && input["kind"] as? String == "reply"
            guard tryBubbleprint, allowedTranslation || allowedReply else { return }
            preview.enabled = true
            attach(preview, to: &input, mixed: mixed, text: text)
            return
        }
        guard useTypingStyle, let approvedSession, approvedSession == LiveSession.approvedToken else { return }
        if let style = try? TypingStyle.load(), style.enabled,
           let portrait = style.portrait, portrait.enabled {
            attach(portrait, to: &input, mixed: mixed, text: text)
            return
        }
        let cues = language.map { writingHints($0, mixed: mixed) } ?? typingCues
        if !cues.isEmpty { input["styleHints"] = cues.map(\.rawValue) }
    }

    func attach(_ profile: VoicePortrait, to input: inout Object, mixed: Bool, text: String) {
        guard let target = input["language"] as? String else { return }
        // Select locally. Never send the saved chat's name, profile seed or
        // audience ID, and never apply a saved audience to a Try preview.
        let audience = tryBubbleprint || previewBubbleprint != nil ? nil : profile.audience(for: approvedChat)
        let active = profile.subset(target, text, mixed, audience)
        if !active.patterns.isEmpty { input["voicePatterns"] = active.patterns }
        if !active.twins.isEmpty { input["voiceTwins"] = active.twins }
        if !active.words.isEmpty { input["voiceLexicon"] = active.words }
    }

    func hostedInput(kind: String, language: ChatLanguage, includeVoice: Bool = true, mixed: Bool = false) -> Object {
        var input: Object = ["kind":kind,"primary":settings.primary.rawValue,"language":language.rawValue]
        if kind != "translation" { addStyle(to: &input, language: language, mixed: mixed) }
        if includeVoice && previewBubbleprint == nil {
            input["examples"] = (try? VoiceLearning.generalExamples(settings.myTexts)) ?? []
            input["personal"] = VoiceLearning.personalExamples(learned)
        }
        return input
    }

    func hostedCoaching(_ context: ReplyContext, language: ChatLanguage, guidance: Bool) async throws -> Coaching {
        var input = hostedInput(kind: guidance ? "guidance" : "reply", language: language, mixed: context.mixed)
        addStyle(to: &input, language: language, mixed: context.mixed,
                 text: context.turns.suffix(4).map(\.text).joined(separator: " "),
                 previewReply: !guidance && tryBubbleprint && previewBubbleprint != nil)
        if context.mixed { input["mixed"] = true }
        let direction = [replyIntent, approvedChat?.addressForm?.instruction].compactMap { $0 }.joined(separator: "\n")
        if !direction.isEmpty && direction.unicodeScalars.count <= 600 { input["intent"] = direction }
        else if let replyIntent { input["intent"] = replyIntent }
        input["history"] = context.turns.enumerated().map { index, turn -> [String:Any] in
            var row: [String:Any] = ["speaker":turn.speaker.rawValue, "text":turn.text]
            if index > 0 && turn.gapBefore == true { row["gapBefore"] = true }
            return row
        }
        if let screenTurns = context.screenTurns { input["screenTurns"] = screenTurns }
        let request = try await approvedRequest(input, proof:renewedAccess())
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        try LiveService.check(response,data,request:request)
        try verifySession()
        struct Envelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message
            }
            let choices: [Choice]
        }
        let meaning = language != settings.primary || context.mixed
        guard let raw = try? JSONDecoder().decode(Envelope.self,from:data).choices.first?.message.content,
              let value = try? JSONDecoder().decode(Coaching.self,from:Data(raw.utf8)).tidied(),
              value.read.hasVisibleText, value.nextMove.hasVisibleText,
              value.replies.isEmpty || (value.hasThreeChoices && value.replies.allSatisfy({
                  $0.reply.hasVisibleText && (!meaning || $0.meaning.hasVisibleText)
              })) else { throw TranslateIssue("Couldn’t read the reply. Try again.") }
        return value
    }
}

/// Signed-out and signed-in profiles have separate device-only storage.
enum LocalConversationData {
    static func erase(expected: LiveSession? = LiveSession.current()) throws {
        // A locked or unreadable credential does not mean this is a guest.
        let active = try Vault.activeSession()
        guard active?.token == expected?.token else {
            throw TranslateIssue("Your account changed. Check the current account and try again.")
        }
        if let session = active {
            _ = try session.settingConsent(false, pasteboardVersion: 0)
            try Vault.eraseAccountData(host: session.host, id: session.account.accountID)
        } else {
            try Vault.eraseOfflineData()
        }
    }
}
