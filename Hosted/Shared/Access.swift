import Foundation

struct Allowance: Codable {
    let reply: Int
    let guidance: Int
    let translation: Int
}

struct LiveAccount: Codable {
    let accountID: UUID
    let paid: Bool
    let productID: String?
    let remaining: Allowance
    let cap: Allowance
    let plus: Allowance
    let expires: Date
    let reset: Date
}

struct LiveSession: Codable {
    let token: String
    var account: LiveAccount
    let host: String
    var consent = false

    private static let service = "NextBubble Hosted"
    private static let key = "session-v1"

    static func current() -> Self? {
        guard let item = try? Vault.load(Self.self, account: key, service: service),
              item.host == LiveService.host, item.account.expires > Date() else { return nil }
        return item
    }

    static var approvedToken: String? {
        guard let session = current(), session.consent else { return nil }
        return session.token
    }

    func save() throws { try Vault.save(self, account: Self.key, service: Self.service) }

    func remove() throws {
        if Self.current()?.token == token { try Vault.remove(account: Self.key, service: Self.service) }
    }
}

enum LiveService {
    static let host = Bundle.main.object(forInfoDictionaryKey: "NBSERVICE_HOST") as? String ?? ""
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

    fileprivate static func assist(_ data: [String: Any], using approved: String?) throws -> URLRequest {
        guard let approved, approved == LiveSession.approvedToken else { throw TranslateIssue(signIn) }
        var result = try request("assist", data: data, token: approved)
        result.setValue(UUID().uuidString, forHTTPHeaderField: "Idempotency-Key")
        return result
    }

    static func check(_ response: URLResponse, _ body: Data, request: URLRequest? = nil) throws {
        guard let http = response as? HTTPURLResponse else { throw TranslateIssue("Check your connection.") }
        if (200..<300).contains(http.statusCode) { return }
        let error = try? JSONDecoder().decode([String:String].self, from: body)["error"]
        switch (http.statusCode, error) {
        case (_, "daily_limit"):
            throw TranslateIssue("Daily limit reached. Open NextBubble to see when it resets.")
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
            throw TranslateIssue(signIn)
        case (429, _): throw TranslateIssue("Give it a few seconds, then try again.")
        case (400, _), (413, _): throw TranslateIssue("Try a shorter message or fewer examples.")
        default: throw TranslateIssue("NextBubble couldn’t finish. Try again shortly.")
        }
    }

    static func call<T: Decodable>(_ path: String, method: String = "POST", data: [String:Any]? = nil,
                                   token: String? = nil) async throws -> T {
        let request = try request(path, method: method, data: data, token: token)
        let (body, response) = try await AIClient.defaultSession.data(for: request)
        try check(response,body,request:request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { input in
            let raw = try input.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            guard let date = formatter.date(from: raw) else { throw TranslateIssue("Couldn’t read the account date.") }
            return date
        }
        return try decoder.decode(T.self,from: body)
    }
}

extension AIClient {
    func verifySession() throws {
        guard let approvedSession, approvedSession == LiveSession.approvedToken else {
            throw TranslateIssue("Your session changed. Choose the messages again.")
        }
    }

    func approvedRequest(_ data: Object) throws -> URLRequest {
        try LiveService.assist(data, using: approvedSession)
    }

    func hostedInput(kind: String, language: ChatLanguage, includeVoice: Bool = true) -> Object {
        var input: Object = ["kind":kind,"primary":settings.primary.rawValue,"language":language.rawValue]
        if includeVoice {
            var examples: [String] = []
            var available = 6000
            for line in settings.myTexts.split(whereSeparator: \.isNewline).prefix(40) {
                let text = String(VoiceLearning.scrub(String(line)).trimmingCharacters(in: .whitespaces).prefix(600))
                if text.utf16.count > available { break }
                if !text.isEmpty { examples.append(text); available -= text.utf16.count }
            }
            input["examples"] = examples
            input["personal"] = learned.suffix(8).map { VoiceLearning.scrub($0.text) }
        }
        return input
    }

    func hostedCoaching(_ history: [Turn], language: ChatLanguage, screenTurns: Int?,
                        guidance: Bool) async throws -> Coaching {
        var input = hostedInput(kind: guidance ? "guidance" : "reply", language: language)
        if Self.isMixed(history) { input["mixed"] = true }
        if let replyIntent { input["intent"] = replyIntent }
        input["history"] = history.map { ["speaker":$0.speaker.rawValue,"text":$0.text] }
        if let screenTurns, screenTurns < history.count { input["screenTurns"] = screenTurns }
        let request = try approvedRequest(input)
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
        let meaning = language != settings.primary || Self.isMixed(history)
        func present(_ raw: String) -> Bool { !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let raw = try? JSONDecoder().decode(Envelope.self,from:data).choices.first?.message.content,
              let value = try? JSONDecoder().decode(Coaching.self,from:Data(raw.utf8)).tidied(),
              present(value.read), present(value.nextMove),
              value.replies.isEmpty || (value.replies.count == 3 && value.replies.allSatisfy({
                  present($0.reply) && (!meaning || present($0.meaning))
              })) else { throw TranslateIssue("Couldn’t read the reply. Try again.") }
        return value
    }
}

/// Device content and the hosted account have independent lifetimes.
enum LocalConversationData {
    static func erase() throws {
        var settings = try Vault.load()
        settings.myTexts = ""
        settings.aboutMe = ""
        settings.mode = .conversation
        settings.setAutomaticReplies(false, pasteboardVersion: 0)
        try Vault.save(settings)
        try LocalMetrics.setEnabled(false)
        try VoiceLearning.forgetLegacyData()
        try SavedChatStore.keychain.removeAll()
        if let latest = try ChatCaptureInbox.latest(), try !ChatCaptureInbox.consume(latest) {
            throw TranslateIssue("A newer screenshot arrived. Review or discard it from Home.")
        }
    }
}
