import CryptoKit
import DeviceCheck
import Foundation

/// Only the hosted app can start a sponsored exercise. No account credentials,
/// drafts or examples are included in the challenge request.
actor PracticeAttestation {
    static let shared = PracticeAttestation()
    #if ONBOARDING_TESTS && targetEnvironment(simulator)
    private static let device = AccountFixture.PracticeDevice()
    #else
    private static let device = DCAppAttestService.shared
    #endif

    // Purchase QA has a separate, reviewed practice service. Never fall
    // through to the billing host if the signed configuration is incomplete.
    private static var practiceHost: String? {
        guard LiveService.ready else { return nil }
        let configured = Bundle.main.object(forInfoDictionaryKey: "NBPracticeHost") as? String ?? ""
        #if NEXTBUBBLE_REVENUECAT && !NEXTBUBBLE_REVENUECAT_PRODUCTION && !ONBOARDING_TESTS
        guard configured.utf8.count <= 253, configured.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        let host = configured.lowercased()
        let labels = host.components(separatedBy: ".")
        guard host != LiveService.host.lowercased(), labels.count >= 2,
              let suffix = labels.last, suffix.count >= 2, suffix.allSatisfy({ $0.isLetter }),
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                      && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
              }) else { return nil }
        return host
        #else
        return configured.isEmpty ? LiveService.host : nil
        #endif
    }

    static var supported: Bool {
        #if ONBOARDING_TESTS && targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["PRACTICE_FIXTURE"] == "1"
        #elseif PRACTICE_PRODUCTION
        return practiceHost != nil && device.isSupported
        #else
        return false
        #endif
    }

    private struct Key: Codable {
        let id: String
        let replacedAt: Date?
    }
    private struct Challenge: Decodable {
        let challenge: String
        let registered: Bool
    }
    private let service = "NextBubble Practice App Attest"
    private let unavailable = Rehearsal.SponsorshipError.unavailable
    private var busy = false

    private func createKey(host: String, replacing: Bool) async throws -> Key {
        try Task.checkCancellation()
        let key = Key(id: try await Self.device.generateKey(), replacedAt: replacing ? Date() : nil)
        // Persist before the first network call, even if the task was cancelled.
        try Vault.save(key, account: host, service: service)
        return key
    }

    func submit(_ payload: Data, owner: Vault.CaptureContext) async throws -> Data {
        guard Self.supported, let host = Self.practiceHost, !busy else { throw unavailable }
        busy = true
        defer { busy = false }

        let key: Key
        if let stored = try Vault.load(Key.self, account: host, service: service) {
            key = stored
        } else {
            key = try await createKey(host: host, replacing: false)
        }

        let request: URLRequest
        do {
            request = try await signedRequest(payload, host: host, key: key.id)
        } catch DCError.invalidKey {
            // Keychain can outlive a reinstall. A server may also expire a key
            // that Apple has already attested. Never rotate for an HTTP error.
            if let date = key.replacedAt, Date().timeIntervalSince(date) < 86400 { throw unavailable }
            let replacement = try await createKey(host: host, replacing: true)
            request = try await signedRequest(payload, host: host, key: replacement.id)
        }
        try Task.checkCancellation()
        try owner.withCurrent {
            guard Rehearsal.Route.current() == .sponsored else { throw unavailable }
        }
        // Never automatically replay this metered request after a failed POST.
        return try await send(request)
    }

    private func practiceRequest(host: String, challenge: Bool, data: [String: String]) throws -> URLRequest {
        let path = challenge ? "/v1/practice/challenge" : "/v1/practice"
        guard let url = URL(string: "https://\(host)\(path)"), url.host == host else { throw unavailable }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(data)
        return request
    }

    private func signedRequest(_ payload: Data, host: String, key: String) async throws -> URLRequest {
        let first = try practiceRequest(host: host, challenge: true, data: ["keyId": key])
        let data = try await send(first)
        guard data.count <= 1024, let reply = try? JSONDecoder().decode(Challenge.self, from: data),
              reply.challenge.utf8.count == 43,
              reply.challenge.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { throw unavailable }
        let nonce = reply.challenge
        var body = ["keyId": key, "challenge": nonce, "payload": payload.base64EncodedString()]
        if !reply.registered {
            let hash = Data(SHA256.hash(data: Data(nonce.utf8)))
            let proof: Data
            do {
                proof = try await Self.device.attestKey(key, clientDataHash: hash)
            } catch DCError.serverUnavailable {
                // Retry Apple once with the same key and challenge hash.
                try await Task.sleep(for: .seconds(1))
                proof = try await Self.device.attestKey(key, clientDataHash: hash)
            }
            body["attestation"] = proof.base64EncodedString()
        }
        try Task.checkCancellation()
        var bytes = Data("NextBubble.practice.v1\n\(nonce)\n".utf8)
        bytes.append(payload)
        let hash = Data(SHA256.hash(data: bytes))
        let assertion = try await Self.device.generateAssertion(key, clientDataHash: hash)
        body["assertion"] = assertion.base64EncodedString()
        return try practiceRequest(host: host, challenge: false, data: body)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        let (data, response) = try await AIClient.defaultSession.data(for: request)
        try Task.checkCancellation()
        switch (response as? HTTPURLResponse)?.statusCode {
        case 403, 404, 409: throw unavailable
        case 429 where (try? JSONDecoder().decode([String:String].self, from: data)["error"]) == "practice_limit":
            throw Rehearsal.SponsorshipError.limit
        default: try LiveService.check(response, data, request: request)
        }
        return data
    }
}
