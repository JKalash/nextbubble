import Foundation
import CryptoKit

/// Companion-app events only. No free-form properties, keyboard access or disk queue.
@MainActor
final class UsageAnalytics {
    enum Event: String, CaseIterable {
        case opened = "NextBubble.App.opened"
        case setupStarted = "NextBubble.Setup.started"
        case setupCompleted = "NextBubble.Setup.completed"
        case keyboardStep = "NextBubble.Setup.keyboard"
        case pasteStep = "NextBubble.Setup.paste"
        case modeStep = "NextBubble.Setup.mode"
        case accountStep = "NextBubble.Setup.account"
    }

    static let shared = UsageAnalytics()
    static let consentKey = "remoteAnalyticsConsent.v1"
    private static let identityKey = "remoteAnalyticsIdentity.v1"
    private let defaults: UserDefaults
    private let appID: String?
    private let endpoint: URL?
    private let testMode: Bool
    private var session: URLSession?
    private var sentThisSession = Set<Event>()

    var configured: Bool { appID != nil && endpoint != nil }
    var enabled: Bool { defaults.bool(forKey: Self.consentKey) }

    init(defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        self.defaults = defaults
        appID = (bundle.object(forInfoDictionaryKey: "NBTelemetryDeckAppID") as? String)
            .flatMap(UUID.init(uuidString:))?.uuidString
        let namespace = bundle.object(forInfoDictionaryKey: "NBTelemetryDeckNamespace") as? String ?? ""
        endpoint = Self.endpoint(namespace: namespace.hasPrefix("$(") ? "" : namespace)
        testMode = bundle.object(forInfoDictionaryKey: "NBTelemetryDeckProduction") as? String != "YES"
    }

    // Injectable transport for network-free verification of consent and payloads.
    init(defaults: UserDefaults, appID: String, namespace: String, session: URLSession) {
        self.defaults = defaults
        self.appID = UUID(uuidString: appID)?.uuidString
        self.endpoint = Self.endpoint(namespace: namespace)
        self.testMode = true
        self.session = session
    }

    static func endpoint(namespace: String) -> URL? {
        if namespace.isEmpty { return URL(string: "https://nom.telemetrydeck.com/v2/") }
        guard namespace != "w", namespace.count <= 100,
              namespace.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://nom.telemetrydeck.com/v3/\(namespace)/")
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Self.consentKey)
        session?.invalidateAndCancel()
        session = nil
        sentThisSession.removeAll()
        if !enabled { defaults.removeObject(forKey: Self.identityKey) }
        else { record(.opened) }
    }

    func record(_ event: Event) {
        guard enabled, configured, sentThisSession.insert(event).inserted else { return }
        send(type: event.rawValue, counts: [:])
    }

    /// Explicit button action, never an automatic export of local keyboard counts.
    func shareCounts(inserted: Int, edited: Int, requests: Int) {
        send(type: "NextBubble.Replies.snapshot", counts: [
            "NextBubble.inserted": max(0, inserted),
            "NextBubble.edited": max(0, edited),
            "NextBubble.requests": max(0, requests)
        ])
    }

    private func send(type: String, counts: [String: Int]) {
        guard enabled, let appID, let endpoint else { return }
        let identity = defaults.string(forKey: Self.identityKey) ?? UUID().uuidString
        defaults.set(identity, forKey: Self.identityKey)
        let user = SHA256.hash(data: Data((appID + identity).utf8)).map { String(format: "%02x", $0) }.joined()
        var event: [String: Any] = ["appID": appID, "clientUser": user, "type": type,
            "receivedAt": ISO8601DateFormatter().string(from: Date()),
            "isTestMode": testMode ? "true" : "false"]
        if endpoint.lastPathComponent == "v2" {
            event["isTestMode"] = testMode
            if !counts.isEmpty { event["payload"] = counts }
        } else {
            for (key, value) in counts { event[key] = value }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: [event]) else { return }
        if session == nil {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.urlCache = nil
            config.timeoutIntervalForRequest = 10
            session = URLSession(configuration: config)
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        // Best effort: no retries, response logging, background delivery or persistent queue.
        session?.dataTask(with: request).resume()
    }
}
