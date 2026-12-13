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

    static var supported: Bool {
        #if ONBOARDING_TESTS && targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["PRACTICE_FIXTURE"] == "1"
        #elseif PRACTICE_PRODUCTION
        return device.isSupported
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
    private let unavailable = TranslateIssue("Couldn’t verify this practice session. Try again later.")
    private var busy = false

    private func createKey(replacing: Bool) async throws -> Key {
        try Task.checkCancellation()
        let key = Key(id: try await Self.device.generateKey(), replacedAt: replacing ? Date() : nil)
        // Persist before the first network call, even if the task was cancelled.
        try Vault.save(key, account: LiveService.host, service: service)
        return key
    }

    func submit(_ payload: Data, owner: Vault.CaptureContext) async throws -> Data {
        guard Self.supported, !busy else { throw unavailable }
        busy = true
        defer { busy = false }

        let key: Key
        if let stored = try Vault.load(Key.self, account: LiveService.host, service: service) {
            key = stored
        } else {
            key = try await createKey(replacing: false)
        }

        let request: URLRequest
        do {
            request = try await signedRequest(payload, key: key.id)
        } catch DCError.invalidKey {
            // Keychain can outlive a reinstall. A server may also expire a key
            // that Apple has already attested. Never rotate for an HTTP error.
            if let date = key.replacedAt, Date().timeIntervalSince(date) < 86400 { throw unavailable }
            let replacement = try await createKey(replacing: true)
            request = try await signedRequest(payload, key: replacement.id)
        }
        try Task.checkCancellation()
        try owner.withCurrent {
            guard Rehearsal.Route.current() == .sponsored else { throw unavailable }
        }
        // Never automatically replay this metered request after a failed POST.
        return try await send(request)
    }

    private func signedRequest(_ payload: Data, key: String) async throws -> URLRequest {
        let first = try LiveService.request("practice/challenge", data: ["keyId": key])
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
        return try LiveService.request("practice", data: body)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        let (data, response) = try await AIClient.defaultSession.data(for: request)
        try Task.checkCancellation()
        switch (response as? HTTPURLResponse)?.statusCode {
        case 403, 409: throw unavailable
        case 429 where (try? JSONDecoder().decode([String:String].self, from: data)["error"]) == "practice_limit":
            throw TranslateIssue("You’ve used the free practice allowance. Continue offline.", retryable: false)
        default: try LiveService.check(response, data, request: request)
        }
        return data
    }
}
