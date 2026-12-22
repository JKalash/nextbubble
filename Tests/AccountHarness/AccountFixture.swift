#if !targetEnvironment(simulator)
#error("Test account fixtures belong only in the isolated simulator host")
#endif
import Foundation
import Security
#if ONBOARDING_TESTS
import CryptoKit
import DeviceCheck
#endif
import UIKit

// Each test chooses a distinct host. Its fake session can survive a relaunch in
// that test while other tests see no account. Never contact an external service.
final class AccountFixture: URLProtocol {
    // Type one deletion in the UI test, without reading a system clipboard
    // or asking XCTest to type six thousand characters into a scrolling field.
    static var initialSavedMessage: String {
        guard ProcessInfo.processInfo.environment["LONG_DRAFT"] == "1" else { return "" }
        return String(repeating:"team notes ",count:544) + "Meet Friday 8pm!!"
    }

    #if NEXTBUBBLE_REVENUECAT && ONBOARDING_TESTS
    // Exercise the real scoped Keychain after the simulated Apple login.
    private static func checkReaderTransfer() throws {
        precondition(host.hasPrefix("sandboxui-") && host.hasSuffix(".invalid"))
        let original = try Vault.activeSession()!
        func verify(_ language: ChatLanguage) throws {
            let prefs = try Vault.load()
            precondition(prefs.primary == language && prefs.followsDeviceLanguage == false)
            precondition(prefs.myTexts.isEmpty && prefs.automaticReplies == nil)
        }
        try verify(.es)
        try original.remove()
        var guest = try Vault.load()
        precondition(guest.primary == .es && guest.myTexts == "fictional guest sample")
        guest.setExplanationLanguage(.de)
        try Vault.save(guest)
        let limits = Allowance(reply:3, guidance:1, translation:2)
        let account = LiveAccount(accountID:UUID(), paid:false, productID:nil,
                                  remaining:limits, cap:limits, plus:limits,
                                  expires:Date().addingTimeInterval(3600), reset:Date().addingTimeInterval(900))
        let other = LiveSession(token:UUID().uuidString, account:account, host:host)
        try other.save()
        try verify(.de)
        try other.remove()
        try original.save()
        try verify(.es)
    }

    // Run after a real process restart. Only the simulator’s isolated fake
    // account is used. Neither drafts nor persisted records go to test logs.
    private static func checkPracticeStorage(_ expected: String) throws {
        precondition(host.hasPrefix("sandboxui-") && host.hasSuffix(".invalid"))
        precondition(["authored", "preset", "off"].contains(expected))
        let original = try Vault.activeSession()!
        let owner = try Vault.captureContext()
        func check(enabled: Bool, samples: Int) throws {
            let typing = try TypingStyle.load()
            let edits = try EditMemory.load()
            precondition(typing.enabled == enabled && edits.enabled == enabled)
            precondition(typing.samples == 0 && edits.pairs.isEmpty)
            precondition(edits.practice.samples == samples && !edits.hasPracticePreference)
            if samples == 1 {
                var expectedStyle = TypingStyle()
                expectedStyle.record(DraftStyle.practice("maybe later")!)
                precondition(edits.practice == expectedStyle)
            }
        }
        try check(enabled: expected != "off", samples: expected == "authored" ? 1 : 0)
        try original.remove()
        try check(enabled: false, samples: 0)
        let limits = Allowance(reply:3, guidance:1, translation:2)
        let account = LiveAccount(accountID:UUID(), paid:false, productID:nil,
                                  remaining:limits, cap:limits, plus:limits,
                                  expires:Date().addingTimeInterval(3600), reset:Date().addingTimeInterval(900))
        let other = LiveSession(token:UUID().uuidString, account:account, host:host)
        try other.save()
        do {
            try ActivityLearning.set(true, for: owner, samples: [DraftStyle.practice("maybe later")!])
            preconditionFailure("An expired practice grant was accepted")
        } catch {}
        try check(enabled: false, samples: 0)
        try other.remove()
        try original.save()
        try check(enabled: expected != "off", samples: expected == "authored" ? 1 : 0)
    }
    #endif

    static func prepareFirstShare() {
        // Publish on the signed-in relaunch, independent of background GET timing.
        if host.hasPrefix("group-"), LiveSession.current()?.consent == true, try! ChatCaptureInbox.latest() == nil {
            var prefs = try! Vault.load()
            prefs.myTexts = "private example"
            try! Vault.save(prefs)
            let capture = ChatCapture(title:"Private Person",lines:[
                .init(speaker:.them,text:"Tuesday from 1 to 3"),
                .init(speaker:.them,text:"Correction, Tuesday 2:30 to 4:30"),
                .init(speaker:.them,text:"I have a job interview and need cover"),
                .init(speaker:.me,text:"Main building front desk"),
                .init(speaker:.them,text:"Please ask for cover and replies in the group")
            ])
            try! ChatCaptureInbox.publish(capture)
        }
        #if NEXTBUBBLE_REVENUECAT && ONBOARDING_TESTS
        if let phase = ProcessInfo.processInfo.environment["TRIAL_READER_CHECK"],
           let trial = ProcessInfo.processInfo.environment["SETUP_TRIAL"], UUID(uuidString: trial) != nil {
            precondition(host.hasPrefix("sandboxui-") && host.hasSuffix(".invalid"))
            if phase == "seed" {
                precondition(LiveSession.current() == nil)
                var prefs = Preferences()
                prefs.myTexts = "fictional guest sample"
                prefs.setAutomaticReplies(true, pasteboardVersion: 0)
                try! Vault.save(prefs)
            } else {
                precondition(phase == "verify")
                try! checkReaderTransfer()
                UserDefaults.standard.set("verify", forKey: "firstRun.v2." + trial + ".qa.plans.stage")
            }
        }
        if let expected = ProcessInfo.processInfo.environment["VERIFY_TRIAL_LEARNING"],
           let trial = ProcessInfo.processInfo.environment["SETUP_TRIAL"], UUID(uuidString: trial) != nil {
            try! checkPracticeStorage(expected)
            // Reach this checkpoint only if the isolated storage checks ran.
            UserDefaults.standard.set("verify", forKey: "firstRun.v2." + trial + ".qa.plans.stage")
        }
        #endif
        #if ONBOARDING_TESTS
        if let trial = ProcessInfo.processInfo.environment["SETUP_TRIAL"], UUID(uuidString: trial) != nil,
           let chapter = ProcessInfo.processInfo.environment["SEED_FIRST_RUN"].flatMap(Int.init),
           (1...6).contains(chapter) {
            UserDefaults.standard.set(chapter, forKey: "firstRun.v2." + trial + ".chapter")
        }
        #endif
        // Seed the writable domain. Command-line defaults would mask the
        // changes made by Next, Replay and Close until the next launch.
        if let page = ProcessInfo.processInfo.environment["TOUR_PAGE"].flatMap(Int.init) {
            UserDefaults.standard.set(page, forKey: "nextBubbleTourMoment")
            UserDefaults.standard.set(false, forKey: "companionSeenDemo")
            UserDefaults.standard.set(false, forKey: "onboardingSetupActive")
        }
        if host.hasPrefix("upgrade-"), ProcessInfo.processInfo.environment["SEED_PERSONAL"] == "1" {
            let group = Bundle.main.object(forInfoDictionaryKey:"TranslateAccessGroup") as! String
            precondition(group.hasSuffix("org.nextbubble.offline-companion-tests.shared"))
            try! Vault.eraseUnassignedData()
            let old: [String:Any] = [
                kSecClass as String:kSecClassGenericPassword, kSecAttrAccessGroup as String:group,
                kSecAttrService as String:"Smart Translate", kSecAttrAccount as String:"configuration",
                kSecValueData as String:try! JSONEncoder().encode(["apiKey":"fixture-private-key"])
            ]
            let status = SecItemAdd(old as CFDictionary,nil)
            precondition(status == errSecSuccess)
            return
        }
        if host.hasPrefix("namesakes-") {
            precondition(LiveSession.current() == nil)
            if ProcessInfo.processInfo.environment["SEED_NAMESAKES"] == "1" {
                for line in ["Are we still rehearsing?", "Did the contract arrive?"] {
                    var chat = SavedChat(name: "Alex")
                    chat.add(.them, line, language: .en)
                    try! SavedChatStore.keychain.save(chat)
                }
            }
            return
        }
        if host.hasPrefix("shortcut-edits-") {
            precondition(LiveSession.current() == nil)
            if ProcessInfo.processInfo.environment["SEED_EDITS"] == "1" {
                try! EditMemory.update(owner: Vault.captureContext()) { memory in
                    memory.setEnabled(true)
                    for suffix in ["check", "check!", "call"] {
                        memory.learn(.init(source: .reply, language: .en,
                                           before: "let me " + suffix, after: "lemme " + suffix)!)
                    }
                    memory.learn(.init(source: .polish, language: .en, before: "good morning", after: "morning")!)
                }
            }
            return
        }
        if host.hasPrefix("reaction-edits-") {
            precondition(LiveSession.current() == nil)
            if ProcessInfo.processInfo.environment["SEED_EDITS"] == "1" {
                try! EditMemory.update(owner: Vault.captureContext()) { memory in
                    memory.setEnabled(true)
                    for text in ["see you at the show", "save me a seat"] {
                        memory.learn(.init(source: .reply, language: .en, before: text + " 😅", after: text)!)
                    }
                }
            }
            return
        }
        if host.hasPrefix("setupcheck-") || host.hasPrefix("freshsetup-") {
            if ProcessInfo.processInfo.environment["VERIFY_MAYA_RELAUNCH"] == "1" {
                precondition(host.hasPrefix("freshsetup-") && host.hasSuffix(".invalid"))
                precondition(LiveSession.current()?.consent == true)
                let stored = try! TypingStyle.load()
                precondition(stored.enabled && stored.portrait?.enabled == true)
                precondition(stored.portrait?.signature == "Your short replies end on a warm note.")
                return
            }
            // The simulator retains offline preferences and checks across test runs.
            precondition(LiveSession.current() == nil)
            let service = "NextBubble Setup Check"
            for key in try! Vault.accounts(service:service) {
                try! Vault.remove(account:key,service:service)
            }
            if host.hasPrefix("freshsetup-") {
                try! Vault.save(Preferences())
                return
            }
            // Previous automatic practice succeeded. Tap-only is new on this device.
            KeyboardSetupCheck.recordKeyboardAvailable()
            KeyboardSetupCheck.recordSamplePaste(automatic:true)
            var prefs = Preferences()
            prefs.setAutomaticReplies(false,pasteboardVersion:0)
            try! Vault.save(prefs)
            return
        }
        if ProcessInfo.processInfo.environment["LONG_DRAFT"] == "1",
           let key = ProcessInfo.processInfo.environment["LONG_CHAT_ID"], let id = UUID(uuidString:key) {
            precondition(LiveSession.current() == nil)
            try! SavedChatStore.keychain.save(SavedChat(id:id,name:"Weekend " + key.prefix(6)))
            return
        }
        if host.hasPrefix("saved-end-") {
            // Simulate the keyboard clearing the shared login while its host
            // stays in the foreground. Only the simulator fixture does this.
            let limits = Allowance(reply:3,guidance:1,translation:2)
            let account = LiveAccount(accountID:UUID(), paid:false, productID:nil,
                                      remaining:limits, cap:limits, plus:limits,
                                      expires:Date().addingTimeInterval(3600), reset:Date().addingTimeInterval(900))
            let session = LiveSession(token:token, account:account, host:host)
            try! session.save()
            var chat = SavedChat(name:"Morgan")
            chat.add(.them,"I got the job",language:.en)
            try! SavedChatStore.keychain.save(chat)
            _ = NotificationCenter.default.addObserver(forName:UIResponder.keyboardWillShowNotification,
                                                        object:nil, queue:.main) { _ in
                try! session.remove()
            }
            return
        }
        guard host.hasPrefix("firstshare-") else { return }
        precondition(LiveSession.current() == nil)
        let sample = ChatCapture(title: "Private contact", lines: [
            .init(speaker: .me, text: "I finish at five"),
            .init(speaker: .them, text: "Coffee at six?")
        ])
        try! ChatCaptureInbox.publish(sample)
    }

    static let challenge = "test-challenge"
    static let host = ProcessInfo.processInfo.environment["ACCOUNT_FIXTURE_HOST"] ?? ""
    private static let token = "test-token"
    private static var reads = 0
    private static var billingChecks = 0
    private static var deletionAttempts = 0
    private static var interruptGroup = true
    private static var slowChallengeStarted = false
    private static var limitedChallenge = true
    private static var limitedExchange = true

    #if ONBOARDING_TESTS
    // Hash echoes are test-only. This entire file refuses to compile for devices,
    // and the isolated URLProtocol rejects real hosts before reading any data.
    final class PracticeDevice {
        private var generated = false
        private var interrupted: Data?
        func generateKey() async throws -> String {
            precondition(!generated && host.hasSuffix(".invalid"))
            generated = true
            return practiceID
        }
        func attestKey(_ key: String, clientDataHash: Data) async throws -> Data {
            precondition(key == practiceID)
            if let interrupted {
                precondition(interrupted == clientDataHash, "Apple retry must use the same challenge")
            } else {
                interrupted = clientDataHash
                throw DCError(.serverUnavailable)
            }
            return clientDataHash
        }
        func generateAssertion(_ key: String, clientDataHash: Data) async throws -> Data {
            precondition(key == practiceID)
            return clientDataHash
        }
    }

    private static let practiceID = Data(repeating: 255, count: 32).base64EncodedString()
    private static var pendingNonce: String?
    private static var registered = false

    private func practiceBody() -> [String:String] {
        precondition(ProcessInfo.processInfo.environment["PRACTICE_FIXTURE"] == "1")
        precondition(request.url?.scheme == "https")
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        precondition(request.value(forHTTPHeaderField: "X-Practice-Installation") == nil)
        if let body = request.httpBody {
            return try! JSONDecoder().decode([String:String].self, from: body)
        }
        let stream = request.httpBodyStream!
        stream.open()
        defer { stream.close() }
        return try! JSONSerialization.jsonObject(with: stream) as! [String:String]
    }
    #endif

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        precondition(ProcessInfo.processInfo.environment["TOUR_PAGE"] == nil,
                     "The interactive tour must work without network requests")
        guard let url = request.url, url.host == Self.host, Self.host.hasSuffix(".invalid") else {
            fatalError("The account harness only accepts isolated fixtures")
        }
        let authorized = request.value(forHTTPHeaderField: "Authorization") == "Bearer " + Self.token
        func send(_ body: [String:Any], status: Int = 200) {
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                           headerFields: ["Content-Type":"application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
            client?.urlProtocolDidFinishLoading(self)
        }
        switch (request.httpMethod, url.path) {
        #if ONBOARDING_TESTS
        case ("POST", "/v1/practice/challenge"):
            precondition(practiceBody() == ["keyId": Self.practiceID])
            precondition(Self.pendingNonce == nil)
            let nonce = Data(SHA256.hash(data: Data(UUID().uuidString.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            Self.pendingNonce = nonce
            send(["challenge": nonce, "registered": Self.registered])
        case ("POST", "/v1/practice"):
            let envelope = practiceBody()
            let nonce = Self.pendingNonce!
            Self.pendingNonce = nil
            let payload = Data(base64Encoded: envelope["payload"]!)!
            let text = String(decoding: payload, as: UTF8.self)
            let signed = ["NextBubble.practice.v1", nonce, text].joined(separator: "\n")
            var expected = ["keyId": Self.practiceID, "challenge": nonce, "payload": payload.base64EncodedString(),
                            "assertion": Data(SHA256.hash(data: Data(signed.utf8))).base64EncodedString()]
            if !Self.registered {
                expected["attestation"] = Data(SHA256.hash(data: Data(nonce.utf8))).base64EncodedString()
            }
            precondition(envelope == expected, "Wrong proof, signed bytes, challenge, or registration state")
            Self.registered = true
            let input = try! JSONSerialization.jsonObject(with: payload) as! [String:Any]
            if input["practice"] as? String == "bubbleprint" {
                precondition(Set(input.keys) == ["kind","practice","primary","language","voiceStudy"])
                precondition(input["kind"] as? String == "reply" && input["language"] as? String == "en" && input["primary"] as? String == "en")
                precondition(input["voiceStudy"] as? [String] == ["i cancelled it actually", "yes please", "all good thanks"])
                if ProcessInfo.processInfo.environment["FIXTURE_BUBBLEPRINT_ERROR"] == "1" {
                    send(["error":"invalid_input"], status: 400)
                    return
                }
                let report: [String:Any] = [
                    "signature":"Your short replies end on a warm note.",
                    "moves":[["topic":"warm_close","pattern":"You soften a quick yes with please.",
                              "scope":"casual English","evidence":"yes please"]],
                    "plain":"No problem. Thanks for asking.",
                    "styled":"no worries thanks for asking"
                ]
                let content = String(decoding: try! JSONSerialization.data(withJSONObject: report), as: UTF8.self)
                send(["choices":[["message":["content":content]]]])
                return
            }
            precondition(Set(input.keys) == ["kind","practice","primary","language","history","draft","scene","styleHints"])
            let history = input["history"] as! [[String:String]]
            let action = input["practice"] as! String
            var value = ["text1":"sigues por aquí?", "meaning1":"still around?"]
            if ProcessInfo.processInfo.environment["PRACTICE_LIMIT"] == "1", action == "translate" {
                send(["error":"practice_limit"], status: 429)
                return
            }
            if action == "translate", ProcessInfo.processInfo.environment["FIXTURE_FRENCH_PRACTICE"] == "1" {
                precondition(input["primary"] as? String == "fr" && input["language"] as? String == "en")
                precondition(history == [["speaker": "them", "text": "Are you coming to dinner on Saturday?"]])
                precondition(input["draft"] as? String == "qui d’autre vient ?")
                value = ["text1":"who else is coming?", "meaning1":"qui d’autre vient ?"]
            } else if action == "translate" {
                precondition(input["draft"] as? String == "maybe later")
                value = ["text1":"igual luego", "meaning1":"maybe later"]
            } else if action == "ideas" {
                precondition(input["draft"] as? String == "" && history.count == 1)
                value = ["text1":"sí, qué tienes en mente?", "meaning1":"yeah, what did you have in mind?",
                         "text2":"puede ser, dónde estás?", "meaning2":"maybe, where are you?",
                         "text3":"ya me fui, otro día", "meaning3":"I’ve left, another day"]
            } else if action == "compare" {
                precondition(history.count == 6 && history[1]["speaker"] == "assisted")
                precondition(input["language"] as? String == input["primary"] as? String)
                value = ["text1":"Let me check and get back to you.", "meaning1":"",
                         "text2":"lemme check and get back to u", "meaning2":""]
                if ProcessInfo.processInfo.environment["PRACTICE_SAME"] == "1" {
                    value["text2"] = value["text1"]
                }
            } else {
                precondition(action == "partner" && input["draft"] as? String == "")
                // The next fictional turn depends on the conversation the app
                // actually submitted. A missing or misattributed line must fail.
                switch history.last?["text"] {
                case nil:
                    precondition(history.isEmpty)
                    if let scene = input["scene"] as? String {
                        if scene.hasPrefix("Maya,") {
                            value = ["text1": "can you cover for me tomorrow?", "meaning1":""]
                        } else if scene.hasPrefix("Sam,") {
                            value = ["text1": "so i need your take on something", "meaning1":""]
                        }
                    }
                case "i cancelled it actually":
                    precondition(history.map { $0["speaker"] } == ["them", "me"])
                    precondition(history.map { $0["text"] } == ["ok sit down for a sec\nyou can’t tell ANYONE this\nyou know that rooftop with no sign? the one you only get into if you know someone\nwell. now i know someone 👀\nfriday. you and me. i got us on the list. you in??", "i cancelled it actually"])
                    value = ["text1":"oh no, should i tell sam?", "meaning1":""]
                case "yes please":
                    precondition(history.map { $0["speaker"] } == ["them", "me", "them", "me"])
                    precondition(history.map { $0["text"] } == [
                        "ok sit down for a sec\nyou can’t tell ANYONE this\nyou know that rooftop with no sign? the one you only get into if you know someone\nwell. now i know someone 👀\nfriday. you and me. i got us on the list. you in??", "i cancelled it actually", "oh no, should i tell sam?", "yes please"
                    ])
                    value = ["text1":"will do. anything else?", "meaning1":""]
                case "all good thanks":
                    precondition(history.map { $0["speaker"] } == ["them", "me", "them", "me", "them", "me"])
                    precondition(history.map { $0["text"] } == [
                        "ok sit down for a sec\nyou can’t tell ANYONE this\nyou know that rooftop with no sign? the one you only get into if you know someone\nwell. now i know someone 👀\nfriday. you and me. i got us on the list. you in??", "i cancelled it actually", "oh no, should i tell sam?", "yes please",
                        "will do. anything else?", "all good thanks"
                    ])
                    value = ["text1":"sorted, i told him", "meaning1":""]
                case "meet at 6":
                    precondition(history.last?["speaker"] == "me")
                    value = ["text1":"a las seis sigo en el curro", "meaning1":"I’m still at work at six"]
                case "maybe 7":
                    precondition(history.last?["speaker"] == "me" && history.map { $0["text"] } ==
                        ["sigues por aquí?", "meet at 6", "a las seis sigo en el curro", "maybe 7"])
                    value = ["text1":"a las siete sí, te va bien?", "meaning1":"seven works for me, does that suit you?"]
                case "puede ser, dónde estás?":
                    precondition(history.last?["speaker"] == "assisted" && history.count == 2)
                    value = ["text1":"en el parque", "meaning1":"in the park"]
                case "igual luego":
                    precondition(history.last?["speaker"] == "assisted")
                    value = ["text1":"vale, voy saliendo?", "meaning1":"ok, should I head out?"]
                case "can u wait":
                    precondition(history.last?["speaker"] == "me" && history.map { $0["text"] } ==
                        ["sigues por aquí?", "igual luego", "vale, voy saliendo?", "can u wait"])
                    value = ["text1":"sí, avísame cuando sepas", "meaning1":"sure, let me know when you know"]
                default:
                    preconditionFailure("Unexpected fictional conversation")
                }
            }
            let content = String(decoding: try! JSONSerialization.data(withJSONObject: value), as: UTF8.self)
            send(["choices":[["message":["content":content]]]])
        #endif
        case ("POST", "/v1/challenge"):
            if ProcessInfo.processInfo.environment["FIXTURE_SLOW_LOGIN"] == "1" {
                precondition(!Self.slowChallengeStarted, "Sign-in feedback must not request another challenge")
                Self.slowChallengeStarted = true
                // Hold only this simulator fixture response, never the main actor.
                Thread.sleep(forTimeInterval: 8)
            }
            if Self.host.hasPrefix("limited-"), Self.limitedChallenge {
                Self.limitedChallenge = false
                send(["error":"slow_down"], status:429)
                return
            }
            send(["nonce": Self.challenge])
        case ("POST", "/v1/sign-in"):
            if Self.host.hasPrefix("limited-"), Self.limitedExchange {
                Self.limitedExchange = false
                send(["error":"slow_down"], status:429)
                return
            }
            // Exchange itself supplies the initial balance. No follow-up GET is required.
            Self.reads = 1
            Self.billingChecks = 0
            send(["token": Self.token, "account": Self.account(3)])
        case ("POST", "/v1/billing/refresh") where authorized && Self.host.hasPrefix("sandboxui-"):
            Self.reads += 1
            Self.billingChecks += 1
            if ProcessInfo.processInfo.environment["FIXTURE_OTHER_DEVICE"] == "retry", Self.billingChecks == 1 {
                send(["error":"unavailable"], status:503)
                return
            }
            var result = Self.account(3)
            if ProcessInfo.processInfo.environment["FIXTURE_CANCEL_RENEWAL"] == "1",
               var plan = result["revenueCat"] as? [String:Any] {
                plan["renews"] = false
                result["revenueCat"] = plan
            }
            send(result)
        case ("GET", "/v1/account") where authorized:
            Self.reads += 1
            if Self.host.hasPrefix("planexpiry-") && Self.reads == 3 {
                // A failed timer refresh must not keep showing paid limits.
                send(["error":"temporarily_unavailable"],status:503)
                return
            }
            if Self.host.hasPrefix("quota-"), LiveSession.current()?.consent == true {
                var account = Self.account(8)
                account.removeValue(forKey: "productID")
                account["pilotEligible"] = true
                if Self.host.hasPrefix("quota-unverified-") {
                    account.removeValue(forKey: "pilotEligible")
                    account["billingVerificationPending"] = true
                    account["remaining"] = ["reply":0, "guidance":0, "translation":0]
                } else if Self.host.hasPrefix("quota-language-") {
                    account["remaining"] = ["reply":10, "guidance":2, "translation":0]
                } else if Self.host.hasPrefix("quota-pending-") {
                    let pending = Self.reads == 1
                    account["remaining"] = ["reply":8, "guidance":pending ? 0 : 1, "translation":pending ? 0 : 1]
                    account["held"] = ["reply":0, "guidance":pending ? 1 : 0, "translation":pending ? 1 : 0]
                } else if Self.host.hasPrefix("quota-mixed-") {
                    account["remaining"] = ["reply":1, "guidance":0, "translation":0]
                    account["held"] = ["reply":0, "guidance":0, "translation":1]
                } else {
                    precondition(Self.host.hasPrefix("quota-guidance-"))
                    account["remaining"] = ["reply":8, "guidance":0, "translation":35]
                }
                send(account)
                return
            }
            let heldReads = Self.host.hasPrefix("held-") ? 2 : Self.host.hasPrefix("released-") ? 1 : 0
            if Self.reads <= heldReads, LiveSession.current()?.consent == true {
                var account = Self.account(0)
                account["held"] = ["reply":1, "translation":1, "guidance":0]
                send(account)
            } else if Self.host.hasPrefix("revoke-") && Self.reads > 1 {
                send(["error":"sign_in"], status:401)
            } else {
                let resumed = Self.host.hasPrefix("low-") && LiveSession.current()?.consent == true
                send(Self.account(resumed || Self.reads > 1 ? 1 : 3))
            }
        case ("POST", "/v1/assist") where authorized && Self.host.hasPrefix("group-"):
            if Self.host.hasPrefix("group-expired-") {
                send(["error":"sign_in"], status:401)
                return
            }
            let json: Any
            if let data = request.httpBody {
                json = try! JSONSerialization.jsonObject(with:data)
            } else {
                let stream = request.httpBodyStream!
                stream.open()
                defer { stream.close() }
                json = try! JSONSerialization.jsonObject(with:stream)
            }
            let input = json as! [String:Any]
            let messages = input["history"] as! [[String:Any]]
            let expected = ["Correction, Tuesday 2:30 to 4:30", "Main building front desk",
                            "Please ask for cover and replies in the group"]
            guard messages.compactMap({$0["text"] as? String}) == expected,
                  messages.map({$0["gapBefore"] as? Bool}) == [nil,true,nil],
                  !String(describing:input).contains("job interview"),
                  (input["examples"] as? [String])?.isEmpty == true,
                  (input["personal"] as? [String])?.isEmpty == true,
                  (input["intent"] as? String)?.contains("different group") == true,
                  !String(describing:input).contains("Private Person") else { send(["error":"unexpected_context"],status:400); return }
            if Self.host.hasPrefix("group-retry-"), Self.interruptGroup {
                Self.interruptGroup = false
                send(["error":"temporarily_unavailable"],status:503)
                return
            }
            let replies = ["Can anyone cover","Could someone take","Anyone free for"].map {
                ["style":"Ask","reply":$0+" the main building front desk Tuesday 2:30–4:30? Please reply here.","meaning":""]
            }
            let answer: [String:Any] = ["read":"Cover needed","next_move":"Ask the group","replies":replies]
            let content = String(decoding:try! JSONSerialization.data(withJSONObject:answer),as:UTF8.self)
            send(["choices":[["message":["content":content]]]])
        case ("DELETE", "/v1/bubbleprints") where authorized:
            // "Forget all of it" revokes every shared link, as the service does.
            send(["ok":true])
        case ("POST", "/v1/logout") where authorized && Self.host.hasPrefix("low-"):
            send(["ok":true])
        case ("DELETE", "/v1/account") where authorized && Self.host.hasPrefix("offlineerase-"):
            precondition(LiveSession.current()?.consent == false)
            precondition((try! Vault.load()).automaticReplies == nil)
            if ProcessInfo.processInfo.environment["ACCOUNT_RECONNECTED"] == "1" {
                send(["ok":true])
            } else {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            }
        case ("DELETE", "/v1/account") where authorized && Self.host.hasPrefix("free-"):
            precondition(LiveSession.current()?.consent == false)
            precondition((try! Vault.load()).automaticReplies == nil)
            Self.deletionAttempts += 1
            if Self.deletionAttempts == 1 { send(["error":"not_available"],status:503) }
            else { send(["ok":true]) }
        default:
            fatalError("Unexpected account request \(request.httpMethod ?? "?") \(url.path)")
        }
    }

    private static func account(_ left: Int) -> [String:Any] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var account: [String:Any] = [
            // Even a misconfigured endpoint cannot activate StoreKit in a free build.
            "accountID":"01234567-1234-4567-89ab-cdef12345678", "paid":false, "productID":"unexpected.test.plus",
            "cap":["reply":10, "guidance":2, "translation":40],
            "remaining":["reply":left, "guidance":1, "translation":20],
            "plus":["reply":100, "guidance":10, "translation":300],
            "expires":formatter.string(from: Date().addingTimeInterval(3600)),
            "reset":formatter.string(from: Date().addingTimeInterval(900))
        ]
        if host.hasPrefix("sandboxui-") {
            account.removeValue(forKey:"productID")
            account["billingCustomerID"] = "08934567-1234-4567-89ab-cdef12345678"
            if ProcessInfo.processInfo.environment["FIXTURE_PRO_REQUIRED"] == "1" {
                account["proRequired"] = true
                account["cap"] = ["reply":0, "guidance":0, "translation":0]
                account["remaining"] = account["cap"]
            }
            if ProcessInfo.processInfo.environment["FIXTURE_ACTIVE_TRIAL"] == "1" ||
                (ProcessInfo.processInfo.environment["FIXTURE_OTHER_DEVICE"] != nil && billingChecks > 0) {
                account["paid"] = true
                account["cap"] = account["plus"]
                account["remaining"] = account["plus"]
                account["revenueCat"] = ["plan":"annual", "period":"trial", "renews":true,
                                         "expiresAt":formatter.string(from:Date().addingTimeInterval(3600)),
                                         "verifiedUntil":formatter.string(from:Date().addingTimeInterval(120))]
                return account
            }
            if ProcessInfo.processInfo.environment["FIXTURE_TRIAL_FIRST"] == "1" { return account }
            // Reload fetches /account. Manual status checks use /billing/refresh.
            let reload = ProcessInfo.processInfo.environment["FIXTURE_PRO_ON_RELOAD"] == "1"
            let stage = reload ? (reads > 1 ? 1 : 0) : billingChecks
            if stage == 1 || stage == 2 {
                account["paid"] = true
                account["cap"] = account["plus"]
                account["remaining"] = ["reply":91, "guidance":9, "translation":280]
                account["revenueCat"] = ["plan":"annual", "period":stage == 1 ? "trial" : "grace",
                                         "renews":false, "expiresAt":formatter.string(from:Date().addingTimeInterval(3600)),
                                         "verifiedUntil":formatter.string(from:Date().addingTimeInterval(120))]
            } else if stage == 3 {
                account["billingVerificationPending"] = true
            }
        }
        if host.hasPrefix("planexpiry-"), reads == 2 {
            account.removeValue(forKey:"productID")
            account["billingCustomerID"] = "08934567-1234-4567-89ab-cdef12345678"
            account["paid"] = true
            account["cap"] = account["plus"]
            account["remaining"] = ["reply":91, "guidance":9, "translation":280]
            account["revenueCat"] = ["plan":"annual", "period":"trial",
                                     "expiresAt":formatter.string(from:Date().addingTimeInterval(3600)),
                                     "verifiedUntil":formatter.string(from:Date().addingTimeInterval(4))]
        }
        if host.hasPrefix("loginexpiry-") {
            account.removeValue(forKey:"productID")
            account["pilotEligible"] = true
            account["expires"] = formatter.string(from:Date().addingTimeInterval(8))
        }
        if host.hasPrefix("pilot-") {
            account.removeValue(forKey:"productID")
            account["pilotEligible"] = true
            if reads == 2 || reads == 3 {
                account["cap"] = account["plus"]
                account["remaining"] = ["reply":91, "guidance":9, "translation":280]
                account["testerUntil"] = formatter.string(from:Date().addingTimeInterval(reads == 2 ? 3600 : -5))
            }
        }
        return account
    }
}
