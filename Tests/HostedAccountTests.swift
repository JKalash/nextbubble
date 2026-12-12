import XCTest
@testable import KeyboardHost

final class HostedAccountTests: XCTestCase {
    private func fixture(consent: Bool = false, host: String = "synthetic.invalid", lifespan: Double = 60) -> LiveSession {
        let limits = Allowance(reply: 3, guidance: 1, translation: 10)
        let account = LiveAccount(accountID: UUID(), paid: false, productID: nil, remaining: limits,
            cap: limits, plus: limits, expires: Date().addingTimeInterval(lifespan), reset: Date())
        return LiveSession(token: UUID().uuidString, account: account, host: host, consent: consent)
    }

    func testHostedHasNoPersonalKeyFallbackOrImplicitConsent() throws {
        var settings = Preferences()
        settings.apiKey = "developer-fixture"
        let current = fixture()
        try current.save()
        defer { try? current.remove() }
        XCTAssertFalse(settings.liveRepliesAvailable)
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["text":"hello"]))
        var granted = current
        granted.consent = true
        try granted.save()
        XCTAssertTrue(settings.liveRepliesAvailable)
        let request = try AIClient(settings:Preferences()).approvedRequest(["text":"hello"])
        XCTAssertEqual(request.url?.absoluteString, "https://synthetic.invalid/v1/assist")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"), "Bearer " + current.token)
        XCTAssertNotNil(request.value(forHTTPHeaderField:"Idempotency-Key"))
        try current.save()
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["text":"hello"]))
    }

    func testReplyContextCannotFollowASessionSwitch() throws {
        let first = fixture(consent:true)
        try first.save()
        let previous = AIClient(settings:Preferences())
        XCTAssertNoThrow(try previous.verifySession())
        let second = fixture(consent:true)
        try second.save()
        defer { try? second.remove() }
        XCTAssertThrowsError(try previous.approvedRequest(["kind":"guidance"]))
        XCTAssertThrowsError(try previous.verifySession())
        let fresh = AIClient(settings:Preferences())
        XCTAssertNoThrow(try fresh.approvedRequest(["kind":"reply"]))
        var denied = second
        denied.consent = false
        try denied.save()
        XCTAssertThrowsError(try fresh.verifySession())
        let unapproved = AIClient(settings:Preferences())
        try second.save()
        XCTAssertThrowsError(try unapproved.approvedRequest(["kind":"translation"]))
    }

    func testExpiredOrDifferentDeploymentRequiresNewSignIn() throws {
        try fixture(consent:true, host:"previous.invalid").save()
        XCTAssertNil(LiveSession.current())
        try fixture(consent:true, lifespan:-1).save()
        XCTAssertNil(LiveSession.current())
        let restored = fixture()
        try restored.save()
        try restored.remove()
        XCTAssertNil(LiveSession.current())
    }

    func testOnlyApprovedExamplesAndNoPersonalBank() throws {
        var settings = Preferences()
        settings.myTexts = "sure\nabc@example.com"
        settings.aboutMe = "excluded biography"
        settings.apiKey = "excluded key"
        var client = AIClient(settings:settings)
        client.voiceChat = "excluded title"
        client.learned = [.init(id:UUID(),text:"see ya")]
        let incoming = client.hostedInput(kind:"translation",language:.en,includeVoice:false)
        XCTAssertNil(incoming["personal"])
        XCTAssertNil(incoming["examples"])
        let reply = client.hostedInput(kind:"reply",language:.es)
        XCTAssertEqual(reply["personal"] as? [String],["see ya"])
        XCTAssertEqual(reply["examples"] as? [String],["sure","[email]"])
        let data = try JSONSerialization.data(withJSONObject:reply)
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("excluded"))
    }

    func testRevocationStopsFurtherRequestsButIgnoresEarlierSessions() throws {
        let old = fixture(consent:true)
        try old.save()
        let stale = try AIClient(settings:Preferences()).approvedRequest(["text":"hello"])
        let current = fixture(consent:true)
        try current.save()
        let request = try AIClient(settings:Preferences()).approvedRequest(["text":"hello"])
        let denied = HTTPURLResponse(url:request.url!,statusCode:401,httpVersion:nil,headerFields:nil)!
        XCTAssertThrowsError(try LiveService.check(denied, Data(), request:stale))
        XCTAssertEqual(LiveSession.current()?.token, current.token)
        XCTAssertThrowsError(try LiveService.check(denied, Data(), request:request))
        XCTAssertThrowsError(try AIClient(settings:Preferences()).approvedRequest(["text":"hello"]))
        let client = AIClient(settings: Preferences())
        XCTAssertThrowsError(try client.makeRequest(system:"ignored",user:"ignored",options:[:]))
    }

    func testEraseOnlyConversationDataInIsolatedHost() throws {
        let session = fixture(consent:true)
        try session.save()
        defer { try? session.remove() }
        var original = Preferences()
        original.setAutomaticReplies(true,pasteboardVersion:123)
        original.automaticScreenshotsSince = Date()
        original.myTexts = "fictional example"
        original.apiKey = "excluded"
        original.mode.name = "old mode"
        try Vault.save(original)
        XCTAssertEqual(try Vault.load().apiKey,"")
        XCTAssertEqual(try Vault.load().mode, .conversation)
        let item = ChatCapture(title:"Example",lines:[.init(speaker:.them,text:"Coffee?")])
        try ChatCaptureInbox.publish(item)
        let chat = try XCTUnwrap(item.conversationToKeep())
        try SavedChatStore.keychain.save(chat)
        try SavedChatStore.keychain.remember(.init(id:UUID(),text:"example"),in:chat.id)
        try LocalMetrics.setEnabled(true)
        try LocalConversationData.erase()
        let settings = try Vault.load()
        XCTAssertTrue(settings.myTexts.isEmpty)
        XCTAssertFalse(settings.suggestsRepliesAutomatically)
        XCTAssertNil(settings.automaticScreenshotsSince)
        XCTAssertNil(try LocalMetrics.load())
        XCTAssertNil(try ChatCaptureInbox.latest())
        XCTAssertTrue(try SavedChatStore.keychain.list().isEmpty)
        XCTAssertEqual(LiveSession.current()?.token,session.token)
        try LocalConversationData.erase()
    }

    func testDailyLimitUsesConsumerWording() throws {
        let response = HTTPURLResponse(url:URL(string:"https://synthetic.invalid")!,statusCode:429,
                                      httpVersion:nil,headerFields:nil)!
        XCTAssertThrowsError(try LiveService.check(response, Data(#"{"error":"daily_limit"}"#.utf8))) { error in
            XCTAssertTrue(error.localizedDescription.contains("Daily limit"))
            XCTAssertFalse(error.localizedDescription.contains("API"))
        }
    }
}
