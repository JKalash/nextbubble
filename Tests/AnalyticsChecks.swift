import Foundation

final class AnalyticsProtocol: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.requests.append(request); Self.lock.unlock()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200,
            httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    static func snapshot() -> [URLRequest] {
        lock.lock(); defer { lock.unlock() }; return requests
    }
}

@main struct AnalyticsChecks {
    @MainActor static func main() async throws {
        let suite = "NextBubble.AnalyticsChecks." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AnalyticsProtocol.self]
        let session = URLSession(configuration: config)
        let analytics = UsageAnalytics(defaults: defaults,
            appID: "11111111-2222-3333-4444-555555555555", namespace: "synthetic", session: session)
        assert(analytics.configured && !analytics.enabled)
        analytics.record(.opened)
        analytics.shareCounts(inserted: 4, edited: 2, requests: 9)
        try await Task.sleep(for: .milliseconds(50))
        assert(AnalyticsProtocol.snapshot().isEmpty, "No request without consent")
        defaults.set(true, forKey: UsageAnalytics.consentKey)
        analytics.record(.opened)
        analytics.record(.opened)
        for _ in 0..<100 where AnalyticsProtocol.snapshot().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let requests = AnalyticsProtocol.snapshot()
        assert(requests.count == 1, "Deduplicate app-open within a process")
        let request = requests[0]
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 8192)
            let count = stream.read(&bytes, maxLength: bytes.count)
            body = Data(bytes.prefix(max(0, count)))
        }
        let events = try JSONSerialization.jsonObject(with: body!) as! [[String: Any]]
        assert(events.count == 1)
        let event = events[0]
        assert(Set(event.keys) == Set(["appID", "clientUser", "type", "receivedAt", "isTestMode"]))
        assert((event["clientUser"] as? String)?.count == 64)
        assert(event["isTestMode"] as? String == "true")
        analytics.setEnabled(false)
        analytics.record(.setupStarted)
        try await Task.sleep(for: .milliseconds(50))
        assert(AnalyticsProtocol.snapshot().count == 1, "No event after withdrawal")
        assert(defaults.string(forKey: "remoteAnalyticsIdentity.v1") == nil)
        assert(UsageAnalytics.endpoint(namespace: "")?.lastPathComponent == "v2")
        let v2Config = URLSessionConfiguration.ephemeral
        v2Config.protocolClasses = [AnalyticsProtocol.self]
        let v2 = UsageAnalytics(defaults: defaults,
            appID: "11111111-2222-3333-4444-555555555555", namespace: "",
            session: URLSession(configuration: v2Config))
        defaults.set(true, forKey: UsageAnalytics.consentKey)
        v2.shareCounts(inserted: 4, edited: 2, requests: 9)
        for _ in 0..<100 where AnalyticsProtocol.snapshot().count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let v2Request = AnalyticsProtocol.snapshot().last!
        var v2Data = v2Request.httpBody
        if v2Data == nil, let stream = v2Request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 8192)
            let count = stream.read(&bytes, maxLength: bytes.count)
            v2Data = Data(bytes.prefix(max(0, count)))
        }
        let v2Event = (try JSONSerialization.jsonObject(with: v2Data!) as! [[String: Any]])[0]
        assert(v2Event["isTestMode"] as? Bool == true)
        assert(v2Event["payload"] as? [String: Int] == ["NextBubble.inserted":4, "NextBubble.edited":2, "NextBubble.requests":9])
        v2.setEnabled(false)
        for invalid in ["w", "../private", "bad/name", "$(UNSET)", "name?query"] {
            assert(UsageAnalytics.endpoint(namespace: invalid) == nil)
        }
        print("Analytics consent and payload checks passed")
    }
}
