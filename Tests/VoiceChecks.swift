import Foundation

// Checks for replies in my voice: the bank, the prompts and Think first. Build and run (bash):
//   xcrun swiftc Shared/{AIClient,Models,Detection,ChatMemory,ChatCapture,Vault,VoiceBank,VoiceReplies,VoiceLearning,Conversation}.swift App/PracticeChat.swift \
//     Tests/VoiceChecks.swift -o /tmp/voicechecks && /tmp/voicechecks

private final class VoiceStub: URLProtocol {
    nonisolated(unsafe) static var requests: [[String: Any]] = []
    nonisolated(unsafe) static var replies: [Any] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var bytes = request.httpBody ?? Data()
        if bytes.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; bytes.append(contentsOf: buffer.prefix(n)) }
        }
        Self.requests.append((try? JSONSerialization.jsonObject(with: bytes) as? [String: Any]) ?? [:])
        let payload = Self.replies.isEmpty ? [:] : Self.replies.removeFirst()
        let choices = ((payload as? [Any]) ?? [payload]).map { item -> [String: Any] in   // an array = several drafts
            ["message": ["content": String(decoding: try! JSONSerialization.data(withJSONObject: item), as: UTF8.self)]]
        }
        let data = try! JSONSerialization.data(withJSONObject: ["choices": choices])
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main
struct VoiceChecks {
    static var failures = 0

    static func check(_ condition: Bool, _ label: String) {
        print(condition ? "PASS" : "FAIL", label)
        if !condition { failures += 1 }
    }

    static func sample() -> VoiceBank {
        let ex = { (a: String, r: Int, p: Int, c: [String], m: String) in VoiceBank.Example(a: a, r: r, p: p, c: c, m: m) }
        return VoiceBank(file: .init(version: 1, relations: ["a guy on a dating app", "mum"],
            cards: ["a guy on a dating app": "- usually 2 words", "mum": "- usually 3 words"],
            examples: [
                ex("Grindr", 0, 1, ["Them: tienes sitio?"], "si\nven"),
                ex("Grindr", 0, 2, ["Them: foto?"], "[photo]\nmas foto?"),
                ex("Grindr", 0, 3, ["Them: que buscas"], "buscas ya?"),
                ex("WhatsApp", 1, 4, ["Them: tienes sitio para cenar?"], "yes hb"),
                ex("WhatsApp", 1, 4, ["Them: how was work"], "long day"),
            ]))
    }

    static func payload(_ read: String, _ replies: [String]) -> [String: Any] {
        ["read": read, "next_move": read.isEmpty ? "" : "ask where",
         "replies": replies.enumerated().map { ["style": "S\($0.offset)", "reply": $0.element, "meaning": "m\($0.offset)"] }]
    }

    static var planPayload: [String: Any] {
        ["read": "he can't until 11", "next_move": "ask where", "facts": ["They cannot meet until 11."],
         "unknowns": ["Meeting place"], "boundaries": [],
         "approaches": ["yes after 11, ask where", "suggest tomorrow", "suggest drinks first"]]
    }

    static func system(_ request: [String: Any]) -> String {
        ((request["messages"] as? [[String: String]])?.first?["content"]) ?? ""
    }

    static func user(_ request: [String: Any]) -> String {
        ((request["messages"] as? [[String: String]])?.last?["content"]) ?? ""
    }

    static func thread(_ count: Int) -> ChatThread {
        var t = ChatThread()
        for i in 0..<count { t.add(i % 2 == 0 ? .them : .me, i == 1 ? "no puedo hasta las 11" : "msg \(i)", language: .es) }
        return t
    }

    static func personBank() -> VoiceBank {
        let ex = { (r: Int, p: Int, c: String, m: String, w: Double) in
            VoiceBank.Example(a: "WhatsApp", r: r, p: p, c: ["Them: " + c], m: m, w: w)
        }
        let dana = VoiceBank.Habit(count: 1, words: 2, lower: 1, emoji: 0, langs: ["english": 0.8, "lebanese": 0.2], leb: ["hb", "yala"])
        return VoiceBank(file: .init(version: 2, relations: ["brother", "friend"],
            cards: ["brother": "- brother card", "friend": "- friend card"],
            examples: [ex(0, 0, "you coming tonight", "yala hb", 0.9), ex(0, 0, "dinner?", "ye 8", 0.2),
                       ex(1, 1, "you coming tonight", "Yes I will be there!", 1), ex(1, 2, "dinner?", "sure", 0.5)],
            habits: ["brother": dana], names: ["Dana Example", "Taylor Q", "Alex"],
            personCards: ["0": "- Dana's own card"], personHabits: ["0": dana]))
    }

    static func personChecks() async throws {
        let bank = personBank()
        check(bank.people(named: " Dana   EXAMPLE ") == [0] && bank.people(named: "Alex") == [2],
              "One full name matches across casing and extra whitespace")
        for name in ["Da", "Dana", "Dána 🙂", "Dana Other", "Alex علي", "Alex 🐱", "Alexandria"] {
            check(bank.people(named: name).isEmpty, "A partial or similar name cannot choose someone’s voice")
        }
        let duplicates = VoiceBank(file: .init(version: 2, relations: ["friend"], cards: [:], examples: [],
                                              names: ["Alex", "ALEX", "Dana Moore", "Dana Miles"]))
        check(duplicates.people(named: "Alex").isEmpty && duplicates.people(named: "Dana").isEmpty &&
                duplicates.people(named: "Dana Moore") == [2] && duplicates.people(named: nil).isEmpty,
              "Ambiguous names never combine two people's habits")
        check(bank.relation(of: [0]) == "brother", "The person tells me the kind of person")
        let near = bank.pick(app: "WhatsApp", relation: "brother", people: [0], context: ["Them: you coming tonight"], closest: 1, typical: 1)
        check(near.closest.first?.m == "yala hb", "Their own chats come first")
        let prompt = bank.voicePrompt(app: "WhatsApp", relation: "brother", people: [0], context: ["Them: dinner?"], closest: 2, typical: 1)
        check(prompt.contains("Dana's own card") && prompt.contains("Lebanese: only the Lebanese words"),
              "The prompt uses their own style card and the Lebanese rule")

        check(VoiceBank.isLebanese("kifak") && VoiceBank.isLebanese("3am") && VoiceBank.isLebanese("bet2oul")
              && !VoiceBank.isLebanese("3pm") && !VoiceBank.isLebanese("str8") && !VoiceBank.isLebanese("2nd") && !VoiceBank.isLebanese("hello"),
              "Lebanese in Latin letters is told apart from numbers and slang")
        check(VoiceBank.language("yalla hb") == "lebanese" && VoiceBank.language("q tal sexy") == "spanish"
              && VoiceBank.language("see u at 3pm") == "english" && VoiceBank.language("كيفك") == "arabic", "Languages are told apart")
        let habit = bank.habit(relation: "brother", people: [0])!
        check(VoiceBank.offStyle("ye 8", habit) < VoiceBank.offStyle("Yes! I will definitely be there at eight o'clock.", habit),
              "Short and lowercase beats long and proper for my brother")
        check(VoiceBank.offStyle("yala hb", habit) < VoiceBank.offStyle("yalla habibi kifak", habit)
              && VoiceBank.offStyle("ok", habit) < VoiceBank.offStyle("ok كيفك", habit),
              "Lebanese I don't use with him and Arabic script count against a draft")

        VoiceStub.requests = []
        VoiceStub.replies = [[payload("he asks", ["Yes! I will definitely be there.", "Maybe tomorrow would be better for me.", "where"]),
                              payload("he asks", ["ye", "tmrw?", "Where exactly should we meet?"]),
                              payload("", ["", "", ""])]]
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VoiceStub.self]
        var settings = Preferences()
        settings.model = "gpt-5.4-mini" // Personalized reranking route
        settings.thinkFirst = false
        settings.apiKey = "sk-test-0123456789abcdef0123456789abcdef"
        var api = AIClient(settings: settings, session: URLSession(configuration: config), voice: bank)
        api.voiceChat = "Dana Example"
        let best = try await api.coaching(for: thread(4), language: .en)
        check((VoiceStub.requests.first?["n"] as? Int) == 3, "Three drafts in one request when I know how I text them")
        check(best.replies.map(\.reply) == ["ye", "tmrw?", "where"], "Each slot keeps the draft that's most me; broken drafts are dropped")
        check(system(VoiceStub.requests.first ?? [:]).contains("Dana's own card"), "The open chat's name picks their own style")

        // The independent winner for slot 1 and slot 2 used to be "ye".
        VoiceStub.requests = []
        VoiceStub.replies = [[payload("he asks", ["ye", "I would love to if my schedule allows and I can get everything else done in time.", "no thanks"]),
                              payload("he asks", ["I need a minute to check first", "ye", "I will have to decline that invitation."])]]
        let distinct = try await api.coaching(for: thread(4), language: .en)
        check(distinct.replies.map(\.reply) == ["I need a minute to check first", "ye", "no thanks"] &&
              VoiceStub.requests.count == 1, "Personal ranking finds the best distinct set in a single request")

        for duplicates in [["ok", "Me: OK!\n[photo]", "maybe"], ["Café?", "cafe\u{301}", "later"],
                           ["ma ra7", "ma   RA7!", "yalla"], ["ok", "o\u{200B}k", "👍"], ["ok", "\u{200D}", "👍"]] {
            VoiceStub.replies = [payload("he asks", duplicates)]
            do {
                _ = try await api.coaching(for: thread(4), language: .en)
                check(false, "Reject duplicate alternatives after cleaning")
            } catch {
                check(error.localizedDescription.contains("suggestions"), "Reject duplicate alternatives after cleaning")
            }
        }
        VoiceStub.replies = [payload("he asks", ["👍", "👎", "no\r\nthanks"])]
        let valid = try await api.coaching(for: thread(4), language: .en)
        check(valid.replies.map(\.reply) == ["👍", "👎", "no thanks"], "Keep different emoji and flatten CRLF in a single bubble")
    }

    static func permissionChecks() throws {
        enum Failure: Error { case store }
        for existing in [false, true] {
            let grant = UUID()
            var revoked: UUID?
            do {
                try ActivityLearning.apply(true, typing: { _ in existing ? nil : grant },
                    edits: { _ in throw Failure.store }, revoke: { revoked = $0 })
                check(false, "A partial learning opt-in must report failure")
            } catch Failure.store {
                check(revoked == (existing ? nil : grant), "Only the new typing grant rolls back after a failed transfer")
            }
        }
        for failTyping in [false, true] {
            var attempts = [Bool]()
            do {
                try ActivityLearning.apply(false, typing: { value in
                    attempts.append(value)
                    if failTyping { throw Failure.store }
                    return nil
                }, edits: { value in
                    attempts.append(value)
                    if !failTyping { throw Failure.store }
                }, revoke: { _ in check(false, "Never reverse a pause") })
                check(false, "A partial pause must report failure")
            } catch Failure.store {
                check(attempts == [false, false], "A pause attempts both stores even if one fails")
            }
        }
    }

    static func learningChecks() {
        let document = UUID(), now = Date()
        func field(_ text: String, in id: UUID? = nil) -> DraftExcerpt {
            DraftExcerpt(document: id ?? document, before: text, selected: nil, after: nil)
        }
        var mum = SavedChat(name: "Mum")
        let someoneElse = SavedChat(name: mum.name)
        let edit = ReplyEdit(chatID: mum.id, name: mum.name, field: field(""), suggestion: "Yes I'll be there", now: now)!
        check(ReplyEdit(chatID: nil, name: "Mum", field: field(""), suggestion: "ok") == nil,
              "A screenshot name alone cannot identify a saved conversation")
        check(ReplyEdit(chatID: mum.id, name: mum.name, field: field("other words"), suggestion: "ok") == nil,
              "A suggestion inserted into an existing draft cannot capture unrelated words")
        check(edit.editedText(field("Yes I'll be there "), now: now) == nil,
              "An unedited suggestion isn't a voice example")
        let text = "ye hbb ill be there sunday"
        check(edit.editedText(field(text), now: now) == text && mum.wording == nil,
              "Typing an edit alone saves nothing")
        check(!edit.isCurrent(field(""), now: now) && !edit.isCurrent(field(text, in: UUID()), now: now)
              && !edit.isCurrent(field(text), now: now.addingTimeInterval(601)),
              "Clearing the field, changing documents or waiting ten minutes ends Remember")
        let example = SavedChat.Wording(id: UUID(), text: text)
        mum.remember(example)
        var plain = AIClient(settings: Preferences(), voice: nil)
        plain.voiceChat = someoneElse.name
        check(!plain.voiceSection([]).joined().contains(text), "Matching names never select saved wording")
        plain.approvedChat = mum
        check(plain.voiceSection([]).joined().contains(text) && mum.thread.isEmpty,
              "Remember only provides examples to the selected conversation and keeps them out of its transcript")
        mum.forget(example.id)
        check(mum.wording == nil, "Undo removes just the saved example")
        for i in 0..<30 { mum.remember(.init(id: UUID(), text: "saved-\(i)")) }
        check(mum.wording?.count == 24 && VoiceLearning.promptSection(mum.wording ?? []).count == 10,
              "Saved examples and prompt size are bounded")
        let full = mum
        let undo = mum.remember(.init(id:UUID(), text:"new example"))
        mum.undoRemember(undo)
        check(mum == full, "Undo at capacity restores the displaced wording and original order")
        let olderUndo = mum.remember(.init(id:UUID(), text:"second example"))
        let later = SavedChat.Wording(id:UUID(), text:"another edit")
        mum.remember(later)
        mum.undoRemember(olderUndo)
        check(mum.wording?.count == 23 && mum.wording?.last == later &&
              mum.wording?.first == full.wording?[2], "Undo after a newer write removes only its own example")
        let changed = mum
        mum.undoRemember(olderUndo)
        check(mum == changed, "Undo is idempotent")
        var other = someoneElse
        other.undoRemember(undo)
        check(other == someoneElse, "Undo is bound to the conversation ID, not its name")
        check(VoiceLearning.scrub("mail me a.b@x.com or +34 612 345 678 www.x.com/y") == "mail me [email] or [phone] [link]",
              "Emails, phone numbers and links are removed before saving")
        check((try? VoiceLearning.checkedWording("ma ra7 2e2dar abel l 8")) == "ma ra7 2e2dar abel l 8",
              "An explicit wording example preserves mixed-language spellings")
        check(["\u{200D}", "\u{2067}\u{2069}", "\u{0301}", "\u{3164}", "\u{2800}"].allSatisfy {
            (try? VoiceLearning.checkedWording($0)) == nil
        }, "Invisible edits cannot become examples")
        check((try? VoiceLearning.checkedWording("My password: fictional")) == nil,
              "A credential cannot become reusable wording")
        check((try? VoiceLearning.generalExamples("ok\naccess token:\nfictional")) == nil,
              "Splitting examples into lines cannot separate a protected value from its label")
        var settings = Preferences()
        settings.myTexts = "ok\ncontraseña: fictional"
        var legacy = AIClient(settings: settings, voice: nil)
        var legacyChat = SavedChat(name: "Fictional")
        legacyChat.remember(.init(id:UUID(), text:"otp: fictional"))
        legacyChat.remember(.init(id:UUID(), text:"omw 7abibi"))
        legacy.approvedChat = legacyChat
        let prompt = legacy.voiceSection([]).joined()
        check(!prompt.contains("fictional") && prompt.contains("omw 7abibi") && legacy.voiceExamples == nil,
              "Legacy credentials are withheld on the direct route without removing valid per-chat style")
    }

    static func flowChecks() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VoiceStub.self]
        let session = URLSession(configuration: config)
        var prefs = Preferences()
        prefs.model = "gpt-5.4-mini"
        prefs.plannerModel = "gpt-5.4"
        prefs.thinkFirst = false
        prefs.apiKey = "test-key"
        let bank = sample()
        let api = AIClient(settings: prefs, session: session, voice: bank)

        // Single pass: examples, the context rule and a little thinking.
        VoiceStub.requests = []; VoiceStub.replies = [payload("he can't until 11", ["si / donde?", "Me: ven\n[photo]", "a las 11?"])]
        let one = try await api.coaching(for: thread(4), language: .es)
        let first = VoiceStub.requests.first ?? [:]
        check(VoiceStub.requests.count == 1, "A short chat makes one request")
        check(system(first).contains("How I actually replied in similar moments") && system(first).contains(AIClient.contextRule),
              "The reply prompt has my real examples and the rule to respect what was said")
        check(first["model"] as? String == "gpt-5.4-mini" && first["reasoning_effort"] as? String == "low",
              "Replies use gpt-5.4-mini with a little thinking")
        check(one.replies[1].reply == "ven", "Replies are cleaned of Me: labels and media placeholders")

        // Explicitly opt in for a difficult chat.
        VoiceStub.requests = []
        VoiceStub.replies = [planPayload,
                             payload("", ["si despues de las 11\ndonde?", "mañana mejor?", "tomar algo?"])]
        let two = try await api.coaching(for: thread(14), language: .es, thinkFirst: true)
        let (plan, write) = (VoiceStub.requests.first ?? [:], VoiceStub.requests.last ?? [:])
        check(VoiceStub.requests.count == 2, "An explicit Think first reply makes two requests")
        check(!system(plan).contains("How I actually replied") && system(plan).contains("three short intentions")
              && plan["model"] as? String == "gpt-5.4" && plan["reasoning_effort"] as? String == "medium",
              "The first pass uses GPT-5.4 and omits the voice examples")
        check(system(write).contains("How I actually replied") && user(write).contains("yes after 11, ask where")
              && !user(write).contains("no puedo hasta las 11") && write["model"] as? String == "gpt-5.4-mini"
              && write["reasoning_effort"] as? String == "none", "Mini uses the brief and voice examples to write the drafts")
        check(two.read == "he can't until 11" && two.nextMove == "ask where" && two.replies.map(\.reply) ==
              ["si despues de las 11 donde?", "mañana mejor?", "tomar algo?"],
              "The answer keeps the plan's read and the voice pass's replies, one message each")

        // A previous meeting in a style sample must never become today's plan.
        var french = prefs
        french.primary = .fr
        var friend = AIClient(settings:french, session:session, voice:nil)
        let samples = ["ok ça marche khalas", "merci, on se voit ba3den", "tkt ma fi souci"]
        var approvedFriend = SavedChat(name: "Fictional")
        for sample in samples { approvedFriend.remember(.init(id:UUID(), text:sample)) }
        friend.approvedChat = approvedFriend
        friend.readChat = { $0 == approvedFriend.id ? approvedFriend : nil }
        var timing = ChatThread()
        timing.add(.them, "ma ra7 2e2dar abel l 8, dont wait 3layye", language:.fr)
        for (planFirst, guidance) in [(false,false),(false,true),(true,false)] {
            VoiceStub.requests = []
            VoiceStub.replies = planFirst ? [planPayload] : []
            VoiceStub.replies.append(payload("timing", ["a","b","c"]))
            _ = try await friend.coaching(for:timing, language:.fr, thinkFirst:planFirst, guidance:guidance)
            let writing = VoiceStub.requests.last ?? [:]
            let rules = system(writing)
            check(samples.allSatisfy(rules.contains) && !user(writing).contains("on se voit") &&
                  !rules.contains("Use my wording and examples first") &&
                  rules.contains("plans, times, participants or promises"),
                  "Manual wording stays separate from plans (planning \(planFirst), guidance \(guidance))")
            check(rules.contains("established mix across the options") && rules.contains("can stay in one language") &&
                  rules.contains("nonempty") && rules.contains("French only"),
                  "Each mixed draft has a separate French meaning (planning \(planFirst), guidance \(guidance))")
            if planFirst {
                let planning = system(VoiceStub.requests.first ?? [:])
                check(!planning.contains("on se voit") && planning.contains("Keep vague timing vague"),
                      "Planning cannot borrow a meeting from a style example")
            }
        }

        // A chosen decision must reach the writer even if the brief omits it.
        var directed = api
        let close = "End this exchange kindly. Do not ask a follow-up."
        directed.replyIntent = close
        var invitation = ChatThread()
        invitation.add(.them, "I can't do tonight, how about Saturday?", language:.en)
        var closingPlan = planPayload
        closingPlan["approaches"] = ["Acknowledge", "Thank", "Decline"]
        let closing = payload("a different day", ["got it", "thanks for asking", "gonna pass"])
        for planFirst in [false, true] {
            VoiceStub.requests = []
            VoiceStub.replies = planFirst ? [closingPlan, closing] : [closing]
            let result = try await directed.coaching(for:invitation, language:.en, thinkFirst:planFirst)
            check(VoiceStub.requests.count == (planFirst ? 2 : 1) && VoiceStub.requests.allSatisfy {
                user($0).contains(close) && !system($0).contains(close) &&
                system($0).contains("Boundaries take priority") &&
                !system($0).contains("intent or availability is unknown")
            }, "A private decision survives all passes and never outranks a refusal (planning \(planFirst))")
            check(result.replies.map(\.style) == ["S0","S1","S2"],
                  "Directed replies retain their action labels (planning \(planFirst))")
        }
        var request = ChatThread()
        request.add(.them, "Any chance you could cover my Saturday shift?", language:.en)
        for counteroffer in [false, true] {
            let intent = counteroffer ? "Decline Saturday and offer Sunday." : "Say no kindly."
            directed.replyIntent = intent
            let variants = counteroffer
                ? ["can't do sat, sunday?", "only sunday works", "i can cover sunday instead"]
                : ["sorry i can't", "can't do saturday unfortunately", "thanks for asking but no"]
            for planFirst in [false, true] {
                VoiceStub.requests = []
                let answer = payload("cover request", variants)
                VoiceStub.replies = planFirst ? [closingPlan, answer] : [answer]
                let drafts = try await directed.coaching(for:request, language:.en, thinkFirst:planFirst)
                check(VoiceStub.requests.allSatisfy {
                    user($0).contains(intent) && system($0).contains("counteroffer") &&
                    system($0).contains("explicitly requested")
                } && drafts.replies.map(\.reply) == variants,
                      "All passes distinguish a polite no from an authorized offer")
            }
        }
        directed.replyIntent = close
        var stop = closingPlan
        stop["approaches"] = [String]()
        VoiceStub.requests = []
        VoiceStub.replies = [stop]
        let stopped = try await directed.coaching(for:invitation, language:.en, thinkFirst:true)
        check(stopped.replies.isEmpty && VoiceStub.requests.count == 1,
              "A decision cannot override a planner's no-contact result")

        // A redacted exchange must not become two adjacent statements, even
        // when the writer only gets a short excerpt from the planner.
        let filtered = ChatCapture(title:"Example", lines:[
            .init(speaker:.me,text:"should I cancel the trip?"),
            .init(speaker:.unknown,text:"private question"),
            .init(speaker:.them,text:"I can bring it")
        ])
        for planFirst in [false,true] {
            VoiceStub.requests = []
            VoiceStub.replies = planFirst ? [planPayload] : []
            VoiceStub.replies.append(payload("check", ["a","b","c"]))
            _ = try await api.coaching(for: filtered.thread, language:.es, thinkFirst:planFirst)
            check(VoiceStub.requests.count == (planFirst ? 2 : 1) && VoiceStub.requests.allSatisfy {
                system($0).contains(AIClient.gapRule) &&
                user($0).contains("Me: should I cancel the trip?\n[Messages omitted]\nThem: I can bring it") &&
                !user($0).contains("private question")
            }, "Retain the omission without its contents in every pass (planning \(planFirst))")
        }

        // The per-reply option can override the saved default.
        var always = prefs; always.thinkFirst = true
        VoiceStub.requests = []; VoiceStub.replies = [payload("ok", ["a", "b", "c"])]
        _ = try await AIClient(settings: always, session: session, voice: bank).coaching(for: thread(14), language: .es, thinkFirst: false)
        check(VoiceStub.requests.count == 1, "Think first can be turned off")
        VoiceStub.requests = []; VoiceStub.replies = [planPayload, payload("", ["x", "y", "z"])]
        _ = try await AIClient(settings: always, session: session, voice: bank).coaching(for: thread(2), language: .es)
        check(VoiceStub.requests.count == 2, "Think first can be turned on for short chats")

        // Pasted voice examples also work on the single-request path.
        var pasted = prefs; pasted.myTexts = "buscas ya?"
        VoiceStub.requests = []; VoiceStub.replies = [payload("ok", ["a", "b", "c"])]
        _ = try await AIClient(settings: pasted, session: session, voice: nil, readPreferences: { pasted }).coaching(for: thread(14), language: .es)
        check(VoiceStub.requests.count == 1 && system(VoiceStub.requests[0]).contains("- buscas ya?"),
              "Without a bank it falls back to my pasted texts, one request")

        // Simulate a companion edit after the network received the plan request,
        // before any writer or later follow-up can transmit the old wording.
        for change in ["forgotten line", "removed chat", "deleted examples", "changed facts", "locked storage"] {
            var original = pasted
            original.aboutMe = "fictional profile"
            var changed = original
            if change == "deleted examples" { changed.myTexts = "" }
            if change == "changed facts" { changed.aboutMe = "" }
            var client = AIClient(settings: original, session: session, voice: nil)
            client.approvedChat = approvedFriend
            client.readPreferences = {
                if VoiceStub.requests.isEmpty { return original }
                if change == "locked storage" { throw TranslateIssue("Unavailable") }
                return changed
            }
            client.readChat = { id in
                guard approvedFriend.id == id else { return nil }
                if VoiceStub.requests.isEmpty { return approvedFriend }
                if change == "removed chat" { return nil }
                var current = approvedFriend
                if change == "forgotten line" { current.forget(approvedFriend.wording![0].id) }
                return current
            }
            VoiceStub.requests = []
            VoiceStub.replies = [planPayload, payload("ok", ["a","b","c"])]
            for (planFirst, guidance) in [(true,false),(false,true),(false,false)] {
                var blocked = false
                do {
                    _ = try await client.coaching(for: thread(4), language:.es, thinkFirst:planFirst, guidance:guidance)
                } catch let error as TranslateIssue { blocked = !error.retryable }
                check(blocked && VoiceStub.requests.count == 1 && !system(VoiceStub.requests[0]).contains(samples[0]),
                      "Block stale reply input (\(change), plan \(planFirst), guidance \(guidance))")
            }
        }

        // Translations of my own messages get a few examples; incoming ones don't.
        check(api.translationPrompt(Direction(from: .en, to: .es), text: "where are you").contains("How I actually replied"),
              "My outgoing messages are written in my voice")
        check(!api.translationPrompt(Direction(from: .es, to: .en), text: "donde estas").contains("How I actually replied"),
              "Incoming messages are translated plainly")

        // Older models don't get the thinking setting.
        var old = prefs; old.model = "gpt-4o-mini"
        check(AIClient.reasoning("low", model: old.modelName) == nil && AIClient.reasoning(nil, model: "gpt-5.4-mini") == "none",
              "Older models omit the effort parameter")

        let saved = Data(#"{"model":"gpt-4.1-mini","mode":{"name":"Family","goal":"g","style":"s","rules":"r","replyStyles":["a","b","c"],"app":"Messages","talkingTo":"my sister"}}"#.utf8)
        let loaded = try JSONDecoder().decode(Preferences.self, from: saved)
        let customMode = ChatMode(name: "Family", goal: "g", style: "s", rules: "r", replyStyles: ["a", "b", "c"],
                                  app: "Messages", talkingTo: "my sister")
        check(loaded.modelName == "gpt-6-luna" && loaded.mode == customMode && loaded.thinkFirst == nil,
              "Retired models upgrade while preserving a custom mode")
    }

    static func arabiziChecks() {
        let mixed = ["Shu 3am ta3mel?", "ma ra7 2e2dar abel l 8, dont wait 3layye",
                     "Yalla, on se voit demain bas mesh abel l 6", "kifik ❤️ 7abibti"]
        check(mixed.allSatisfy(LanguageDetector.containsArabizi), "Recognize mixed Lebanese texting across languages and punctuation")
        check(mixed.allSatisfy { LanguageDetector.confidentLanguage(in: $0) == nil &&
            LanguageDetector.detect($0, pair: [.en, .fr], fallback: .fr) == .fr },
              "Mixed speech keeps the existing chat language")
        let ambiguous = ["7abibi", "merci 7abibi", "7abibi 7abibi", "see u at 3am habibi",
                         "the mesh is bas", "Ana and Abel", "A3B2 C7D2", "3pm on the 2nd"]
        check(!ambiguous.contains(where: LanguageDetector.containsArabizi), "Isolated slang, names, times and codes don't decide a dialect")
        check(["shu 3am ta3mel", "7abibi", "yalla kifak OTP 123456", "yalla kifak A3B2",
               "yalla kifak https://example.com"].allSatisfy { !ClipboardFilter.allows($0) },
              "Mixed-language cues never bypass automatic clipboard protections")
    }

    static func editChecks() throws {
        var memory = EditMemory()
        func pair(_ before: String, _ after: String, date: Date = Date()) -> EditMemory.Pair? {
            .init(source: .translation, language: .en, before: before, after: after, date: date)
        }
        let first = pair("let me check", "lemme check")!
        memory.learn(first)
        check(!memory.enabled && memory.pairs.isEmpty, "A habit grant never enables edit memory")
        memory.setEnabled(true)
        for text in ["password abc", "123", "ticket ２", "me@example.org", "see www.example.org", "on Baker Street", "calle mayor", "go to https://test.io", "multiple\nlines"] {
            check(pair("can we talk",text) == nil && pair(text,"can we talk") == nil, "Both sides screened")
        }
        check(pair("same","same") == nil, "Acceptance doesn't teach an edit")
        memory.learn(first)
        memory.learn(first)
        check(memory.styled("let me go",language:.en,mixed:false) == "let me go", "One change isn't a rule")
        let second = pair("let me call","lemme call")!
        memory.learn(second)
        check(memory.styled("let me go",language:.en,mixed:false) == "lemme go", "Repeated equivalent change takes effect locally")
        check(memory.styled("let me go",language:.es,mixed:false) == "let me go", "Language profiles stay separate")
        check(memory.spellings(language:.en,mixed:false) == [.init(from:"let me",to:"lemme")], "Show exactly the spelling used")
        check(memory.styled("Let me check", language:.en, mixed:false) == "Lemme check" &&
              memory.styled("LET ME check", language:.en, mixed:false) == "LET ME check",
              "An initial capital survives the replacement while emphasis stays unchanged")
        var reversed = memory
        reversed.learn(pair("lemme know","let me know")!)
        check(reversed.spellings(language:.en,mixed:false).isEmpty, "A reverse edit stops the rule")
        var casual = EditMemory()
        casual.setEnabled(true)
        casual.learn(pair("Please let me know.", "pls lemme know")!)
        casual.learn(pair("please let me know!", "pls lemme know!")!)
        check(casual.spellings(language:.en,mixed:false).isEmpty,
              "Changes in punctuation alone cannot create a second observation")
        casual.learn(pair("Please let me check?", "pls lemme check")!)
        check(casual.styled("please let me think",language:.en,mixed:false) == "pls lemme think",
              "Two repeated changes in one line teach both shortcuts despite casing and punctuation edits")
        check(casual.styled("please-don’t let me-go",language:.en,mixed:false) == "please-don’t let me-go",
              "Learned forms stay inside whole-word boundaries")
        let proof = casual.shortcutEvidence(language: .en, mixed: false).first { $0.spelling.to == "lemme" }!
        check(proof.distinctDrafts == 2 && proof.edits.count == 3,
              "Shortcut evidence counts distinct drafts and tracks every supporting edit")
        var deleting = casual
        let separate = pair("okay thanks", "okay ty")!
        deleting.learn(separate)
        let token = deleting.permission
        deleting.forget(proof, language: .es, mixed: false)
        check(deleting.permission == token && deleting.pairs.count == 4, "A shortcut belongs to one language")
        deleting.forget(proof, language: .en, mixed: false)
        check(deleting.pairs == [separate] && deleting.permission != token && deleting.enabled &&
              deleting.styled("please let me think", language: .en, mixed: false) == "please let me think",
              "Deleting shared evidence retracts both supported shortcuts but keeps unrelated edits")
        var concurrent = casual
        concurrent.learn(pair("please let me ask", "pls lemme ask")!)
        let newer = concurrent
        concurrent.forget(proof, language: .en, mixed: false)
        check(concurrent == newer, "A stale confirmation never deletes a newer set of edits")
        casual.learn(pair("pls lemme go", "please lemme go")!)
        check(casual.styled("please let me think",language:.en,mixed:false) == "please lemme think",
              "Undoing one shortcut preserves an unrelated habit")
        var changed = EditMemory()
        changed.setEnabled(true)
        changed.learn(pair("please let me come","pls lemme stay")!)
        changed.learn(pair("please let me go","pls lemme go")!)
        check(changed.spellings(language:.en,mixed:false).isEmpty,
              "A meaning change cannot serve as spelling evidence")
        var mixed = EditMemory()
        mixed.setEnabled(true)
        for word in ["merci", "yalla"] {
            mixed.learn(EditMemory.Pair(source:.reply, language:.en, before:word + " habibi, bokra?", after:word + " hbb bkra", mixed:true)!)
        }
        check(mixed.styled("ok habibi bokra", language:.en, mixed:true) == "ok hbb bkra" &&
              mixed.styled("ok habibi bokra", language:.en, mixed:false) == "ok habibi bokra",
              "Multiple bilingual shortcuts stay scoped to mixed conversations")
        var spanish = EditMemory()
        spanish.setEnabled(true)
        for noun in ["sales", "vienes"] {
            spanish.learn(EditMemory.Pair(source:.reply, language:.es, before:"por qué " + noun + "?", after:"xq " + noun)!)
        }
        check(spanish.spellings(language:.es,mixed:false) == [.init(from:"por qué",to:"xq")],
              "A two-word spelling cannot also teach a change to its last word")
        var phrases = EditMemory()
        phrases.setEnabled(true)
        phrases.learn(pair("I don't know yet, what about you?", "idk yet, wbu?")!)
        phrases.learn(pair("I don’t know either, what about you?", "idk either wbu?")!)
        let fresh = "i don’t know, what about you?"
        check(phrases.styled(fresh, language:.en, mixed:false) == "idk, wbu?",
              "New messages use repeated phrase edits even across apostrophe styles")
        check(phrases.styled("I don't know yet", language:.en, mixed:false) == "Idk yet" &&
              phrases.styled("I DON'T KNOW", language:.en, mixed:false) == "I DON'T KNOW",
              "Capitals and emphasis survive abbreviated first-person phrases")
        check(phrases.styled("i don't know, what about yours?", language:.en, mixed:false) == "idk, what about yours?" &&
              phrases.styled(fresh, language:.en, mixed:true) == fresh,
              "Phrase matches cannot consume a longer word or cross into another language profile")
        phrases.learn(pair("idk yet", "i don’t know yet")!)
        check(phrases.styled(fresh, language:.en, mixed:false) == "i don’t know, wbu?",
              "An expanded phrase retires only that shortcut")
        phrases.remove(phrases.pairs.last!.id)
        check(phrases.styled(fresh, language:.en, mixed:false) == fresh,
              "Deleting a distinct supporting edit removes the shortcut")
        // A whole-word match can still abbreviate a different grammatical role.
        var idioms = EditMemory()
        idioms.setEnabled(true)
        for (long, short) in [("right now","rn"), ("to be honest","tbh"), ("by the way","btw"),
                              ("talk to you later","ttyl"), ("let me","lemme"), ("please","pls"),
                              ("what about you","wbu"), ("i don't know","idk")] {
            for ending in ["!", " thanks"] { idioms.learn(pair(long + ending, short + ending)!) }
        }
        check(idioms.spellings(language:.en,mixed:false).count == 8,
              "Exercise all eight active English shortcuts together")
        for text in ["turn right now at the bridge", "is this right now?",
                     "I need you to be honest with me", "I was hurt by the way you left",
                     "Did you let me in?", "it would please her", "I can’t talk to you later",
                     "what about you and him?", "talk to you later about this",
                     "he said “i don't know”", "copy the words \"right now\" exactly",
                     "please quote ‘let me know’ exactly", "i don't know what 'right now' means"] {
            check(idioms.styled(text, language:.en, mixed:false) == text, "Keep the original sense of “\(text)”")
        }
        for (text, expected) in [("right now, yes", "rn, yes"), ("To be honest, no", "Tbh, no"),
                                 ("by the way, thanks", "btw, thanks"), ("ok, talk to you later!", "ok, ttyl!"),
                                 ("i don’t know yet, what about you?", "idk yet, wbu?"),
                                 ("Please let me check", "Pls lemme check")] {
            check(idioms.styled(text, language:.en, mixed:false) == expected, "Use a familiar shortcut in “\(text)”")
        }
        for ending in ["😂", " 👀", ";", "—", "!", "…"] {
            var expanded = idioms
            let original = "i don’t know" + ending
            let suggestion = expanded.styled(original, language:.en, mixed:false)
            check(suggestion == "idk" + ending, "Style a reaction or punctuation without rewriting it")
            expanded.learn(pair(suggestion, original)!)
            check(expanded.styled(original, language:.en, mixed:false) == original &&
                  expanded.styled("what about you?", language:.en, mixed:false) == "wbu?",
                  "Expanding the shortcut beside “\(ending)” retires only that spelling")
        }
        var repeated = idioms
        let twice = "i don't know😂, i don't know!"
        let twiceShort = repeated.styled(twice, language:.en, mixed:false)
        check(twiceShort == "idk😂, idk!", "Apply two eligible phrases around a multi-byte reaction")
        repeated.learn(pair(twiceShort, "i don't know😂, idk!")!)
        check(repeated.styled(twice, language:.en, mixed:false) == twice,
              "Expanding one of two occurrences retires the shortcut")
        var requests = EditMemory()
        requests.setEnabled(true)
        for word in ["espera","ven"] {
            requests.learn(EditMemory.Pair(source:.polish,language:.es,before:word+" por favor",after:word+" porfa")!)
        }
        check(requests.styled("avisa por favor",language:.es,mixed:false) == "avisa porfa" &&
              requests.styled("avisa por favor",language:.pt,mixed:false) == "avisa por favor",
              "Local phrase edits stay in the language that taught them")
        requests.setEnabled(false)
        check(requests.styled("avisa por favor",language:.es,mixed:false) == "avisa por favor",
              "Pausing stops local phrase changes")
        var reactions = EditMemory()
        reactions.setEnabled(true)
        func emojiCues(_ state: EditMemory) -> [WritingCue] {
            state.hints(language: .en, mixed: false, typing: [.emoji]).filter { $0 == .emoji || $0 == .noEmoji }
        }
        let noHeart = pair("sounds good ❤️", "sounds good")!
        reactions.learn(noHeart)
        reactions.learn(pair("Sounds good! 😅", "Sounds good!")!)
        check(emojiCues(reactions).isEmpty, "A repeated phrase is one observation even with a different reaction")
        reactions.learn(pair("yes please 🙌", "no thanks")!)
        reactions.learn(pair("meet here 📍", "meet here")!)
        reactions.learn(pair("keep 😅 this", "keep this")!)
        check(emojiCues(reactions).isEmpty, "A rewrite, location or internal emoji never counts as a reaction edit")
        let noHands = pair("will do 🙌🏾", "will do")!
        reactions.learn(noHands)
        check(emojiCues(reactions) == [.noEmoji], "Two distinct trailing reaction removals override an emoji tendency")
        check(!reactions.hints(language: .es, mixed: false).contains(.noEmoji) &&
              !reactions.hints(language: .en, mixed: true).contains(.noEmoji),
              "Reaction edits stay in the same language and script group")
        check(reactions.styled("great 😅", language:.en, mixed:false) == "great 😅",
              "A preference never strips emoji from the user's text")
        var reloaded = try JSONDecoder().decode(EditMemory.self, from: JSONEncoder().encode(reactions))
        check(emojiCues(reloaded) == [.noEmoji], "Recompute emoji preference from the local pairs after relaunch")
        reloaded.remove(noHands.id)
        check(emojiCues(reloaded).isEmpty, "Deletion immediately retracts an emoji preference")
        reactions.learn(pair("see you soon", "see you soon 😊")!)
        check(emojiCues(reactions).isEmpty, "One opposite edit withdraws the preference")
        reactions.learn(pair("that works", "that works❤️")!)
        check(emojiCues(reactions) == [.emoji], "Repeated additions can reverse the preference")
        reactions.setEnabled(false)
        check(emojiCues(reactions).isEmpty, "Pausing learning also pauses use of reaction edits")
        reactions.setEnabled(true)
        reactions.prune(now: Date().addingTimeInterval(EditMemory.lifetime+1))
        check(emojiCues(reactions).isEmpty, "Emoji preferences expire with their evidence")
        let previous = memory.permission
        memory.remove(second.id)
        check(memory.permission != previous && memory.styled("let me go",language:.en,mixed:false) == "let me go", "Deletion retracts evidence")
        for _ in 0..<50 { memory.learn(pair("wait for me","hang on")!) }
        check(memory.pairs.count == EditMemory.limit, "Bounded memory")
        memory.learnPractice([DraftStyle("okay sounds good")!])
        check(memory.practice.samples == 1, "Save a practice observation")
        memory.setEnabled(false)
        check(memory.hints(language:.en,mixed:false).isEmpty, "Disable pauses use")
        memory.prune(now: Date().addingTimeInterval(EditMemory.lifetime+1))
        check(memory.pairs.isEmpty && memory.practice.samples == 0, "Expired history is removed")
    }

    static func practicePreferenceChecks() throws {
        let options = ["Let me check the marigolds.", "lemme check the marigolds"]
        func decide(_ index: Int?, _ rewrite: String = "", _ versions: [String] = []) -> PracticeFeedback {
            PracticeFeedback(versions: versions.isEmpty ? options : versions, selected: index, rewrite: rewrite, language: .en)
        }
        // The last rewrite belongs after the three chat turns. Both shortcut
        // and reaction learning scan the newest evidence first.
        func practiceWithReview(_ turns: [(String, String)], before: String, after: String) throws -> EditMemory {
            let edits = turns.map { EditMemory.Pair(source: .practice, language: .en, before: $0.0, after: $0.1)! }
            let feedback = decide(0, after, [before, "another way"])
            var value = EditMemory()
            value.setEnabled(true)
            value.learnPractice([], edits: edits, feedback: feedback)
            return try JSONDecoder().decode(EditMemory.self, from: JSONEncoder().encode(value))
        }
        let expanded = try practiceWithReview([("let me check", "lemme check"), ("let me call", "lemme call")],
                                             before: "lemme ask", after: "let me ask")
        check(expanded.pairs.map(\.after) == ["let me ask", "lemme call", "lemme check"],
              "The exercise ends with the rewrite, displayed first after reloading")
        check(expanded.styled("let me see", language: .en, mixed: false) == "let me see",
              "A final expansion retires an earlier practice shortcut")
        let learned = try practiceWithReview([("lemme ask", "let me ask"), ("let me check", "lemme check")],
                                            before: "let me call", after: "lemme call")
        check(learned.styled("let me see", language: .en, mixed: false) == "lemme see",
              "Two recent confirmations can rebuild a practice shortcut after an earlier reversal")
        var forgetting = learned
        let separate = EditMemory.Pair(source: .reply, language: .en, before: "good morning", after: "morning")!
        forgetting.learn(separate)
        let oldGrant = forgetting.permission
        forgetting.removePractice()
        let reloaded = try JSONDecoder().decode(EditMemory.self, from: JSONEncoder().encode(forgetting))
        check(reloaded.enabled && reloaded.permission != oldGrant && !reloaded.hasPractice &&
              reloaded.pairs == [separate] &&
              reloaded.styled("let me see", language: .en, mixed: false) == "let me see",
              "Forget practice retracts its spellings and raw edits without touching keyboard edits")

        let editDate = Date()
        let fresh = EditMemory.Pair(source: .practice, language: .en, before: "let me call", after: "lemme call", date: editDate)!
        var aged = EditMemory()
        aged.setEnabled(true)
        aged.learnPractice([DraftStyle("okay sounds good")!], now: editDate.addingTimeInterval(1 - EditMemory.lifetime))
        aged.learnPractice([], edits: [fresh], now: editDate)
        aged.prune(now: editDate.addingTimeInterval(2))
        check(aged.practice.samples == 0 && aged.hasPractice && aged.pairs == [fresh],
              "Expiring older practice patterns keeps a fresh practice edit visible for removal")
        aged.setEnabled(false)
        aged.removePractice()
        check(!aged.enabled && !aged.hasPractice && aged.pairs.isEmpty,
              "Edits-only practice can be forgotten while learning stays paused")
        let reaction = try practiceWithReview([("okay", "okay 🙂"), ("done", "done 🙂")],
                                             before: "will do 🙂", after: "will do")
        check(reaction.reactionPreference(language: .en, mixed: false) == nil,
              "Removing an emoji in the final rewrite cancels the earlier reaction signal")
        // Original wording in practice can teach an Arabizi habit, never a digit-bearing pair.
        let mixedDrafts = ["7abibi bring the marigolds", "still out hala2?", "ma3 the florist"]
        let votes = mixedDrafts.compactMap { decide(nil, $0).sample }
        check(votes.count == 3 && votes.allSatisfy(\.arabizi),
              "Familiar digit words in authored practice count even with an English sentence")
        let correction = decide(1, mixedDrafts[0])
        check(correction.correction == nil && !correction.hasPreference && correction.sample == nil,
              "A change to AI text cannot bypass the strict edit filters or turn into an authored sample")
        check(!EditMemory.safe(mixedDrafts[2]) &&
              EditMemory.Pair(source: .practice, language: .en, before: "come outside", after: mixedDrafts[1]) == nil,
              "Practice never stores the digit spelling as an edit or setup sample")
        let excluded = ["7abibi at 7", "ma3 ١٢", "meet rn 3am", "wait 7abibi49", "code hala2",
                        "pin 7abibi", "my_id_7abibi", "ma3 ８", "7abibi@home.test", "ma3 https://example.com",
                        "7abibi ᵃ⁴", "ma3 code: AX7F", "ma3 his street", "go now\n7abibi", "ma3 7abibi\u{200B} now"]
        for (i, line) in excluded.enumerated() {
            check(decide(nil, line).sample == nil, "Practice keeps private or ambiguous numeric input out of counters (case \(i+1))")
        }
        var mixedMemory = EditMemory()
        mixedMemory.learnPractice(votes)
        check(!mixedMemory.hasPractice, "Mixed practice retention requires opt-in")
        mixedMemory.setEnabled(true)
        mixedMemory.learnPractice(votes)
        let encoded = String(decoding: try JSONEncoder().encode(mixedMemory), as: UTF8.self)
        check(mixedMemory.pairs.isEmpty && mixedMemory.hints(language: .en, mixed: true).contains(.arabizi)
              && !encoded.contains("marigolds") && !encoded.contains("7abibi") && !encoded.contains("hala2"),
              "Opt-in keeps only aggregate habits from mixed drafts")
        check(!mixedMemory.hints(language: .es, mixed: false).contains(.arabizi),
              "A monolingual task does not inherit the mixed spelling cue")
        mixedMemory.removePractice()
        check(!mixedMemory.hasPractice && mixedMemory.hints(language: .en, mixed: true).isEmpty,
              "Forgetting the practice counters removes the mixed spelling cue")
        let pick = decide(1)
        check(pick.hasPreference && pick.correction == nil && pick.sample == nil,
              "A blind pick produces a preference, never a draft or edit")
        check(!decide(nil).hasPreference && !decide(2).hasPreference && !decide(0, "", ["only one"]).hasPreference,
              "Skipped, Neither and invalid comparisons are silent")
        check(!decide(0, "", ["let me check", "lemme check"]).hasPreference,
              "Shared traits and alternative wording are not preferences")
        check(!decide(0, "", ["let me check", "Wait for code"]).hasPreference &&
              !decide(1, "", ["wait 123", "Wait please"]).hasPreference,
              "Filter both alternatives before counting a preference")
        let rewritten = decide(0, "lemme check the marigolds later")
        check(!rewritten.hasPreference && rewritten.correction?.before == options[0] &&
              rewritten.correction?.after == "lemme check the marigolds later" && rewritten.sample == nil,
              "A genuine correction takes priority and is counted once")
        let neither = decide(nil, "one sec please")
        check(!neither.hasPreference && neither.sample != nil && neither.correction == nil,
              "Neither plus fresh wording keeps just an authored pattern")
        for text in [options[0], options[1], "person@example.com"] {
            let item = decide(0, text)
            check(item.correction == nil && item.sample == nil && !item.hasPreference && decide(nil, text).sample == nil,
                  "Copying either variant or entering a private value yields no evidence")
        }
        var memory = EditMemory()
        memory.learnPractice([], feedback: pick)
        check(!memory.hasPractice, "No opt-in, no pick retained")
        memory.setEnabled(true)
        let legacy = try JSONEncoder().encode(memory)
        let oldMemory = try JSONDecoder().decode(EditMemory.self, from: legacy)
        check(!oldMemory.hasPractice, "Old edit memory without a preference field still loads")
        let now = Date()
        memory.learnPractice([], feedback: pick, now: now)
        let stored = try JSONEncoder().encode(memory)
        memory = try JSONDecoder().decode(EditMemory.self, from: stored)
        check(memory.hasPracticePreference && memory.hasPractice && memory.pairs.isEmpty &&
              memory.practice.samples == 0 && !String(decoding: stored, as: UTF8.self).contains("marigolds"),
              "Preference survives reload with neither text nor authored sample count")
        var opposite = memory
        opposite.learnPractice([], feedback: decide(0))
        check(!opposite.hasPractice, "Opposing picks cancel instead of accumulating a history")
        var expired = memory
        expired.prune(now: now.addingTimeInterval(EditMemory.lifetime))
        check(!expired.hasPractice && !expired.hasPracticePreference, "Picks expire even when there were no drafts")
        for _ in 0..<50 { memory.learnPractice([], feedback: pick) }
        check(memory.hints(language: .en, mixed: false).isEmpty &&
              memory.styled("let me check", language: .en, mixed: false) == "let me check",
              "Picks alone never teach cues or replacement spellings")
        let drafts = [DraftStyle("hold on")!, DraftStyle("wait please")!]
        memory.learnPractice(drafts)
        check(memory.hints(language: .en, mixed: false) == [.lowercase, .noPeriod],
              "Two authored observations can be confirmed only for contrasting traits")
        check(memory.hints(language: .en, mixed: true).isEmpty && memory.hints(language: .es, mixed: false).isEmpty,
              "A preference stays in the language of the comparison")
        check(memory.hints(language: .en, mixed: false, typing: [.sentenceCase, .periods]).isEmpty,
              "Typing habits outrank a choice")
        var corrected = memory
        corrected.learnPractice([], feedback: decide(1, "Let me wait."))
        let result = corrected.hints(language: .en, mixed: false)
        check(!result.contains(.lowercase) && !result.contains(.noPeriod),
              "A correction overrides repeated picks")
        memory.setEnabled(false)
        check(memory.hints(language: .en, mixed: false).isEmpty, "Paused choices stay inactive")
        memory.setEnabled(true)
        let grant = memory.permission
        memory.removePractice()
        check(!memory.hasPractice && memory.permission != grant &&
              memory.hints(language: .en, mixed: false).isEmpty, "Forgetting practice clears votes and invalidates queued writes")
    }

    static func checkPracticeStudy() throws {
        var portrait = VoicePortrait()
        portrait.collect("unsubmitted sentence")
        portrait.collect("edited sentence", correctionFrom: "before sentence", receipt: UUID())
        portrait.collect("practice correction", correctionFrom: "practice original", practice: true)
        portrait.collect("with receipt", receipt: UUID(), practice: true)
        let previous = try JSONDecoder().decode(VoicePortrait.self, from: JSONEncoder().encode(portrait))
        check(previous.batch().count == 4 && previous.practiceStudy(language: "en") == nil,
              "Old drafts and edits never qualify as practice even when enough have accumulated")
        let replies = ["so what happened", "tell me more", "i can wait"]
        for line in replies { portrait.collect(line, practice: true) }
        let first = portrait.history!.first!.key!
        portrait.moves = [.init(topic:"old", pattern:"Unsubmitted detail", locked:true, references:[first])]
        for rebuild in [false, true] {
            let copy = rebuild ? portrait.practiceSnapshot(rebuilding: true) : portrait
            guard let (lines, input) = copy.practiceStudy(language: "en") else {
                check(false, "Practice replies should produce a study")
                continue
            }
            check(Set(lines) == Set(replies) && input["voiceStudy"] as? [String] == lines,
                  "Only deliberate practice messages enter the review and rebuild")
            check(input["corrections"] == nil && (input["existing"] as? [[String:Any]])?.isEmpty == true,
                  "No corrections or patterns derived from unverified old evidence leave the phone")
            let bytes = try JSONSerialization.data(withJSONObject: input)
            let json = String(decoding: bytes, as: UTF8.self)
            let excluded = previous.pending.map(\.text) + previous.pending.compactMap(\.before)
            check(excluded.allSatisfy { !json.contains($0) },
                  "Neither side of an edit appears anywhere in a practice request")
        }
        let known = portrait.history!.last!.key!
        portrait.moves.append(.init(topic:"question", pattern:"Ends with a question", references:[known]))
        portrait.forgotten.insert("oldhabit")
        let fresh = ["where next", "let me check", "brb"]
        let again = portrait.practiceRequest(lines: fresh, language: "en")
        let context = again["existing"] as? [[String:Any]]
        check(context?.count == 1 && context?.first?["topic"] as? String == "question"
              && again["forgotten"] as? [String] == ["oldhabit"] && again["voiceStudy"] as? [String] == fresh,
              "Returning practice carries eligible patterns and exclusions without older messages")
        portrait.enabled = false
        check(portrait.practiceStudy(language: "en") == nil, "Pausing excludes previously collected practice")
        let paused = portrait.practiceRequest(lines: fresh, language: "en")
        check((paused["existing"] as? [[String:Any]])?.isEmpty == true,
              "Paused traits cannot steer a new practice session")
    }

    static func checkLocalBubbleprint() throws {
        // Reject unsafe, duplicate, or incomplete inputs.
        for bad in [["one", "two"], ["same", "same", "other"],
                    ["i cancelled it", "code: 1234", "all good thanks"],
                    ["ok", "password:", "fictional"]] {
            check(VoicePortrait.localSketch(lines: bad, language: .en) == nil,
                  "Local Bubbleprint refuses incomplete, duplicate or private replies")
        }

        // Grounded local Bubbleprint across all 6 languages and style combinations.
        let cases: [(ChatLanguage, [String], [String])] = [
            (.en, ["i cancelled it actually", "yes please", "all good thanks"], ["lowercase_starts", "omit_periods", "short_replies"]),
            (.en, ["Sounds great.", "I can make Friday work.", "Looking forward to it."], ["sentence_case", "final_periods", "short_replies"]),
            (.en, ["omg pls wait!!", "can u check??", "yesss pls 😂"], ["casual_shorthand", "expressive_punctuation", "lowercase_starts"]),
            (.es, ["que guay jaja", "si claro dime", "vale nos vemos"], ["lowercase_starts", "omit_periods", "short_replies"]),
            (.fr, ["trop bien merci", "oui carrement", "a plus tard"], ["lowercase_starts", "omit_periods", "short_replies"]),
            (.it, ["che bello grazie", "si certo dimmi", "a dopo ciao"], ["lowercase_starts", "omit_periods", "short_replies"]),
            (.pt, ["que legal valeu", "sim claro pode ser", "ate logo"], ["lowercase_starts", "omit_periods", "short_replies"]),
            (.de, ["klingt super danke", "ja klar gern", "bis dann"], ["lowercase_starts", "omit_periods", "short_replies"]),
            (.en, ["Wait what happened over there on the rooftop yesterday afternoon.",
                   "honestly that sounds pretty wild and unexpected to me",
                   "Maybe we should double check everything before deciding!"], ["sentence_case"])
        ]
        for (language, lines, expectedTopics) in cases {
            guard let report = VoicePortrait.localSketch(lines: lines, language: language) else {
                check(false, "Local Bubbleprint builds for \(language.rawValue)")
                continue
            }
            check(report.moves.map(\.topic) == expectedTopics,
                  "Local Bubbleprint topics match observed style in \(language.rawValue)")
            check(report.moves.allSatisfy { move in
                guard let quote = move.evidence, quote.hasVisibleText else { return false }
                return lines.contains(where: { $0.contains(quote) })
            }, "Every local Bubbleprint move cites a verbatim reply excerpt in \(language.rawValue)")
            check(EditMemory.safe(report.styled) && report.signature?.hasVisibleText == true,
                  "Local Bubbleprint demo is editable and has a signature in \(language.rawValue)")
            var portrait = VoicePortrait()
            for line in lines { portrait.collect(line, practice: true) }
            portrait.merge(report, lines: lines)
            check(portrait.moves.count == expectedTopics.count && portrait.pending.isEmpty,
                  "Local Bubbleprint merges cleanly into VoicePortrait in \(language.rawValue)")
            let restored = try VoicePortrait.importData(portrait.exportData())
            check(restored.moves.count == expectedTopics.count,
                  "Local Bubbleprint survives export/import round trip in \(language.rawValue)")
        }
    }

    static func checkBubbleprintDocument() throws {
        let start = Date(timeIntervalSince1970:1_750_000_000)
        var profile = VoicePortrait()
        let observation = VoicePortrait.Move(topic:"pause",pattern:"You pause before asking.",evidence:"waittt")
        let study = VoicePortrait.Report(moves:[observation],plain:"Where?",styled:"waittt where??")
        for (day,text) in ["waittt where", "waittt who", "waittt did she go", "waittt really", "waittt he did"].enumerated() {
            let time = start.addingTimeInterval(Double(day) * 86400)
            profile.collect(text,now:time)
            profile.merge(study,lines:[text],now:time)
        }
        check(profile.moves.first?.strength == "habit" && profile.moves.first?.count == 5, "Days and verified evidence determine habit strength")
        check(profile.history?.count == 5 && profile.pending.isEmpty, "Reviewed evidence stays local and leaves the pending batch")
        let learned = profile.moves, evidence = profile.history
        for _ in 0..<4 { profile.recordSelection("waittt should we",language:"en",chosen:true) }
        check(profile.moves == learned && profile.history == evidence, "Selections cannot manufacture or strengthen observations")
        var aged = profile
        aged.merge(.init(moves:[],plain:"a",styled:"a"),lines:[],now:start.addingTimeInterval(190 * 86400))
        check(aged.moves.first?.strength == "emerging", "An old unsupported conclusion decays one step")
        aged.setLocked("pause",true)
        aged.merge(.init(moves:[.init(topic:"pause",pattern:"",operation:"retire")],plain:"a",styled:"a"),lines:[])
        check(aged.moves.first?.locked == true, "Locks survive retirement and aging")
        var rebuilt = profile
        rebuilt.change("mine",to:"Leave my questions short")
        rebuilt.rebuild()
        check(rebuilt.moves.map(\.topic) == ["mine"] && rebuilt.batch().count == 5,"Rebuild keeps manual preferences and replays local evidence")
        rebuilt.discardPending()
        check(rebuilt.history?.isEmpty == true && rebuilt.batch().isEmpty,"Discarded material cannot reappear in a rebuild")
        var deleted = profile
        deleted.change("pause",to:nil)
        deleted.rebuild()
        deleted.merge(study,lines:["waittt who"])
        check(deleted.moves.isEmpty && deleted.forgotten.contains("pause"),"Rebuilding respects deletions")
        let words = ["amber","silver","blue","green","azure","yellow","violet","orange","red","white","pink","purple","navy","black","teal","mint","gold","grey","lilac","plum"]
        for word in words.dropLast() { profile.collect("its " + word) }
        check(profile.batch().isEmpty,"Recurring analysis waits for twenty lines")
        profile.collect("its plum")
        check(profile.batch().count == 20,"The twentieth eligible line opens a review")
        var fresh = VoicePortrait()
        for word in words { for other in words { fresh.collect("i like " + word + " and " + other) } }
        let first = fresh.batch()
        check(first.count == 200 && fresh.pending.count == 400,"The review limit does not truncate the evidence queue")
        var preview = fresh
        preview.collect("see u soon",correctionFrom:"see you soon")
        let visible = preview.nextSamples()
        check(visible.map(\.text) == preview.batch() && visible.first?.before == "see you soon",
              "The preview shows the same correction that displaces the last draft in a full batch")
        fresh.merge(.init(moves:[],plain:"a",styled:"a"),lines:first)
        check(fresh.pending.count == 200 && fresh.batch().isEmpty,"Two ordinary reviews cannot run in the same day")
        var corrected = VoicePortrait()
        let receipt = UUID()
        corrected.collect("see u soon",correctionFrom:"see you soon",receipt:receipt)
        corrected.retract(receipt)
        check(corrected.history?.isEmpty == true && corrected.pending.isEmpty,"Undo retracts the observed edit from history")
        corrected.collect("see u soon",correctionFrom:"see you soon lol")
        corrected.collect("u go first",correctionFrom:"you go first lol")
        let lexicon = VoicePortrait.Lexicon(substitutions:[.init(from:"you",to:"u",languages:["en"],count:999)],
            avoid:[.init(text:"lol",count:99),.init(text:"fake",count:99)])
        let twin = VoicePortrait.Example(text:"can u call",language:"en",shows:["short_form"])
        let leak = VoicePortrait.Example(text:"see u soon",language:"en",shows:["short_form"])
        let edited = VoicePortrait.Move(topic:"short_form",pattern:"You shorten a pronoun.",evidence:" u ")
        corrected.merge(.init(moves:[edited],plain:"a",styled:"b",examples:[twin,leak],lexicon:lexicon),
                        lines:["see u soon","u go first"])
        check(corrected.lexicon?.substitutions.first?.count == 2 && corrected.lexicon?.avoid.map(\.text) == ["lol"],"Verify substitutions and negative vocabulary from real edits")
        check(corrected.selectedTwins(for:"en",text:"hello",mixed:false) == ["can u call"],"Only verified fictional examples travel")
        let compact = try VoicePortrait.importData(corrected.compactData())
        check(compact.moves.count == 1 && compact.lexicon == nil && compact.examples == nil,
              "Offline QR carries traits without the potentially large private vocabulary or examples")
        var local = VoicePortrait()
        local.contexts = [.init(id:"close",label:"friends")]
        local.moves = [.init(topic:"private_scope",pattern:"With friends",context:"close")]
        check(local.selected(for:"en",text:"hi",mixed:false).isEmpty && local.selected(for:"en",text:"hi",mixed:false,context:"close") == ["With friends"],"Audience evidence requires an explicit match")
        var multilingual = corrected
        let phrase = VoicePortrait.Word(text:"porfa", languages:["es"],count:2)
        multilingual.lexicon?.phrases = [phrase]
        multilingual.lexicon?.avoid = [.init(text:"gracias",languages:["es"],count:2)]
        multilingual.lexicon?.emoji = [.init(text:"🤙",languages:["es"],count:1)]
        func hints(_ language: String) -> String {
            multilingual.selectedLexicon(for:language,text:"hey",mixed:false).joined()
        }
        check(!hints("en").contains("porfa") && !hints("en").contains("gracias") && !hints("en").contains("🤙")
              && hints("es").contains("porfa") && hints("es").contains("gracias") && hints("es").contains("🤙"),
              "Vocabulary follows the target language, including negative preferences and emoji")
        multilingual.avoidWord("porfa")
        check(hints("es").contains("Avoid “porfa”") && hints("es").components(separatedBy:"porfa").count == 2, "Manual exclusions beat learned phrases")
        multilingual.removeWord(phrase,negative:false)
        multilingual.removeWord(multilingual.lexicon!.avoid[0],negative:true)
        multilingual.merge(.init(moves:[],plain:"a",styled:"a",lexicon:.init(phrases:[phrase])),lines:["vale porfa"])
        check(!hints("es").contains("porfa"),"A fresh review cannot restore dismissed vocabulary")
        multilingual.avoidWord("porfa")
        check(hints("es").contains("Avoid “porfa”"), "The writer can restore an exclusion explicitly")
        multilingual.moves.append(.init(topic:"private_scope",pattern:"Friends only",context:"close"))
        multilingual.examples = [.init(text:"friend example",language:"en",shows:["short_form","private_scope"])]
        check(multilingual.selectedTwins(for:"en",text:"hey",mixed:false).isEmpty,
              "A public trait cannot drag a second private trait into a general example")
        let bytes = try profile.exportData()
        var doc = try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
        let raw = String(decoding:bytes,as:UTF8.self)
        check(doc["format"] as? String == "bubbleprint" && !raw.contains("waittt") && !raw.contains("references") && !raw.contains("pending"),"Portable v1 omits drafts and evidence pointers")
        var traits = doc["traits"] as! [[String:Any]]
        doc["future"] = ["test":true]; traits[0]["futureTrait"] = 44; doc["traits"] = traits
        let decoded = try VoicePortrait.importData(JSONSerialization.data(withJSONObject:doc))
        let encoded = String(decoding:try decoded.exportData(),as:UTF8.self)
        check(encoded.contains("futureTrait") && encoded.contains("future") && !decoded.enabled && decoded.history?.isEmpty == true,"Unknown fields survive without enabling learning")
        let approved = String(decoding:try profile.exportData(including:["pause"]),as:UTF8.self)
        check(approved.contains("\"real\":true") && approved.contains("waittt") && !approved.contains("waittt where"),"Explicit quote exports are marked and never expand to full source")
        doc["version"] = 2
        check((try? VoicePortrait.importData(JSONSerialization.data(withJSONObject:doc))) == nil,"Refuse unknown document versions")
        var old = VoicePortrait()
        old.moves = [observation]
        old.migrateLegacyEvidence()
        check(old.history?.first?.text == "waittt" && !old.enabled && old.batch().isEmpty,"Migration requires fresh permission for expanded learning")
        var style = TypingStyle()
        style.setEnabled(true)
        style.portrait = profile
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        try Vault.protectedProfile(in:root,name:"fixture") { file in
            try style.write(to:file)
            let saved = try TypingStyle.read(from:file)
            check(saved == style,"Atomic document storage survives reopening")
            let competing = try? Vault.protectedProfile(in:root,name:"fixture") { _ in true }
            check(competing == nil,"A concurrent keyboard write cannot race the app")
        }
    }

    static func checkPortrait() throws {
        let now = Date()
        var style = TypingStyle()
        style.setEnabled(true)
        check(style.portrait == nil && style.activePatterns.isEmpty, "Local counters never start cloud sampling")
        var profile = VoicePortrait()
        for text in ["waittt really", "ok haha", "lemme check", "ok haha", "code is 123123", "https://example.org"] {
            profile.collect(text, now: now)
        }
        let lines = profile.batch(now: now)
        check(lines.count == 3 && !lines.contains(where: { $0.contains("123") }), "Distinct, filtered samples")
        check(profile.batch(now: now.addingTimeInterval(-1)).isEmpty, "Future samples cannot be sent")
        let observation = VoicePortrait.Move(topic: "elongation", pattern: "You stretch surprised reactions.", evidence: "waittt")
        let invented = VoicePortrait.Move(topic: "humor", pattern: "Unsupported", evidence: "never written")
        let report = VoicePortrait.Report(moves: [observation, invented], plain: "Really?", styled: "reallyyy?")
        profile.merge(report, lines: lines, now: now)
        check(profile.moves.count == 1 && profile.moves.first?.pattern == observation.pattern && profile.moves.first?.references?.count == 1 && profile.pending.isEmpty, "Only grounded patterns survive")
        var mature = profile
        for i in 1..<20 { mature.change(UUID().uuidString, to: "Custom " + String(i)) }
        mature.collect("waittt seriously", now: now)
        check(mature.pending.count == 1, "Full profiles keep gathering evidence for refinements")
        var refined = observation
        refined.pattern = "You stretch the pause before a surprised question."
        mature.merge(.init(moves: [refined], plain: "Wow", styled: "wow"), lines: ["waittt seriously"])
        check(mature.moves.count == 20 && mature.moves.last?.pattern == refined.pattern && mature.moves.last?.count == 2, "New evidence can refine an existing topic at capacity")
        profile.change("elongation", to: "Only with close friends")
        profile.merge(report, lines: lines)
        check(profile.moves.first?.pattern == "Only with close friends", "User edits win")
        profile.change("elongation", to: nil)
        profile.merge(report, lines: lines)
        check(profile.moves.isEmpty, "Forgotten topics cannot reappear")
        for i in 0..<24 { profile.change(UUID().uuidString, to: "Preference " + String(i)) }
        profile.collect("private fictional draft")
        style.portrait = profile
        check(style.activePatterns.count == 24 && !style.activePatterns.contains("private fictional draft"), "Full profile grows without exposing drafts")
        check(profile.selected(for: "en", text: "hello", mixed: false).count == 20, "Only relevant working set travels")
        mature.change("removed_observation", to: nil)
        let data = try mature.exportData()
        let imported = try VoicePortrait.importData(data)
        check(!imported.enabled && imported.moves.count == 20 && imported.moves.allSatisfy { $0.evidence == nil } &&
              imported.pending.isEmpty && imported.seed == mature.seed && imported.forgotten == mature.forgotten, "Backups restore paused without drafts, grants or default quotes")
        let full = try VoicePortrait.importData(mature.exportData(including: ["elongation"]))
        check(full.moves.map(\.evidence) == mature.moves.map(\.evidence) && full.moves.map { $0.custom == true } == mature.moves.map { $0.custom == true } && full.moves.allSatisfy { $0.references == nil }, "Opt-in export preserves approved quotes and manual overrides without evidence IDs")
        var scoped = VoicePortrait()
        scoped.moves = [.init(topic: "first", pattern: "English only", language: "en"),
                        .init(topic: "second", pattern: "Spanish only", language: "es")]
        check(scoped.selected(for: "es", text: "hi", mixed: false) == ["Spanish only"], "Language scopes constrain writing")
        scoped.collect("hi there", correctionFrom: "hi there")
        check(scoped.pending.isEmpty, "Unaltered generated text never enters the sample")
        scoped.collect("hi there", correctionFrom: "hello there")
        check(scoped.corrections(for: ["hi there"]).first?["before"] == "hello there", "Corrections retain provenance")
        style.setEnabled(false)
        check(style.activePatterns.isEmpty && style.portrait?.pending.isEmpty == true, "Pause clears pending samples")
    }

    static func checkTypingStyle() throws {
        try checkPortrait()
        try checkPracticeStudy()
        try checkLocalBubbleprint()
        try checkBubbleprintDocument()
        var style = TypingStyle()
        check(!style.enabled && style.activeCues.isEmpty, "Typed style is opt-in")
        for text in ["okay marigold pls", "can u wait??"] {
            style.record(DraftStyle(text)!)
        }
        check(style.cues.isEmpty, "Two short drafts do not establish a habit")
        style.record(DraftStyle("hey u free??")!)
        check(style.activeCues.isEmpty, "Practice can preview tendencies while sharing stays off")
        style.setEnabled(true)
        check(style.activeCues == [.lowercase,.brief,.shorthand,.emphatic], "Three drafts can establish casing, length and abbreviation preferences")
        let data = String(decoding: try JSONEncoder().encode(style), as: UTF8.self)
        check(!data.contains("marigold") && !data.contains("wait") && !data.contains("free"),
              "The typing profile contains counters, never draft words")
        var forgotten = style
        forgotten.forgetPattern(.lowercase)
        check(forgotten.enabled && forgotten.permission != style.permission, "Forgetting invalidates old typing grants")
        check(forgotten.activeCues == [.brief,.shorthand,.emphatic], "Forget one pattern without erasing others")
        var practice = EditMemory()
        practice.setEnabled(true)
        practice.learnPractice(["okay marigold pls", "can u wait??", "hey u free??"].compactMap(DraftStyle.practice))
        let editGrant = practice.permission
        practice.forgetPattern(.lowercase)
        check(practice.permission != editGrant && practice.practice.cues == forgotten.cues,
              "Forgotten practice cues match forgotten typing cues")
        let grant = style.permission
        style.setEnabled(false)
        check(style.activeCues.isEmpty, "Pausing hides all style hints")
        style.setEnabled(true)
        check(grant != style.permission, "Resuming creates a new grant")
        for text in ["", "code: 9999", "see https://example.com", "me@example.org", "passcode 123456", "call +34612345678"] {
            check(DraftStyle(text) == nil,"Skip sensitive or empty drafts")
        }
        let edited = StyleEdit("Que haces mañana?")!
        check(edited.match("q haces mañana?")?.shorthand == true, "Abbreviation edits count")
        check(edited.match("q haces hoy?") == nil && edited.match("Que haces mañana?") == nil,
              "Changes of intent and unedited model output teach nothing")
        check(StyleEdit("meet at 6.30")?.match("meet at 630") == nil, "Preserve internal punctuation")
        var changes = TypingStyle()
        for _ in 0..<3 { changes.recordEdit(from: edited.before, to: edited.match("q haces mañana?")!) }
        check(changes.cues == [.lowercase,.shorthand], "Only changed traits vote")
        check(DraftStyle("ma3 mum")?.arabizi == true, "Recognized Arabizi is eligible")
        for _ in 0..<72 { style.record(DraftStyle("I tend to write a longer sentence these days.")!) }
        check(style.cues.contains(.sentenceCase) && style.cues.contains(.periods) && !style.cues.contains(.brief),
              "New habits outweigh older samples")
    }

    static func practiceChecks() throws {
        for language in ChatLanguage.allCases {
            let lesson = PracticeDialogue.lesson(language)
            check(lesson.language == language && lesson.lines.count == 4 && lesson.scene.unicodeScalars.count <= 160,
                  "Practice opens and wraps up in \(language.rawValue)")
            let words = lesson.starters
            check(lesson.sampleReply(words.yes) == lesson.suggested &&
                  lesson.sampleReply(words.no.uppercased()) == lesson.decline &&
                  lesson.sampleReply(" " + words.maybe + " ") == lesson.tentative &&
                  Set([lesson.decline, lesson.suggested, lesson.tentative]).count == 3 &&
                  !lesson.affirmative(lesson.decline) && !lesson.affirmative(lesson.tentative),
                  "The three sample choices preserve different intentions in \(language.rawValue)")
            for answer in [words.yes + "?", words.no + " " + words.yes, words.maybe + "…", lesson.decline, lesson.suggested] {
                check(lesson.sampleReply(answer) == nil, "Never replace a qualified or complete draft with a sample")
            }
            check(lesson.foreign.language == (language == .en ? .es : .en)
                  && lesson.foreign.copyQuestion != lesson.copyQuestion && lesson.foreign.copyReply != lesson.copyReply,
                  "Copy help inserts only the foreign reply for \(language.rawValue)")
            check(lesson.affirmative(lesson.suggested.lowercased()) && !lesson.affirmative("no"),
                  "Practice preserves a refusal in \(language.rawValue)")
        }
        let spanish = PracticeDialogue.lesson(.es)
        check(spanish.affirmative("Sí") && !spanish.affirmative("y") && spanish.foreign.copyReply == "Yes, perfect. See you!",
              "Spanish practice recognizes consent and inserts English only for the foreign chat")
        check(Rehearsal.reversesAbility("thanks, I can only stay briefly", "merci fik dal chwe"),
              "Reject the observed first-to-second-person flip in practice")
        check(!Rehearsal.reversesAbility("I can come later", "fiyye eje baaden") &&
               Rehearsal.reversesAbility("you can call later, I cannot", "fiyye te7ke ba3den, ma fiyye"),
              "Keep first person distinct even if a later clause switches speaker")
        func practiceText(_ action: Rehearsal.Help, _ language: ChatLanguage, _ draft: String, _ text: String) throws -> String? {
            let json = try JSONSerialization.data(withJSONObject: ["text1":text, "meaning1":draft])
            let message = ["content":String(decoding: json, as: UTF8.self)]
            let data = try JSONSerialization.data(withJSONObject: ["choices":[["message":message, "finish_reason":"stop"]]])
            return try Rehearsal.decode(data, action: action, language: language, base: .en, draft: draft).first?.text
        }
        let french = "tu peux venir quand tu as fini"
        let mixed = "you can come quand t’as fini"
        check((try? practiceText(.translate, .fr, "you can come when you’re done", french)) == french &&
              (try? practiceText(.polish, .en, mixed, mixed)) == mixed,
              "French fini is not a first-person Arabizi ability in practice translation or mixed Polish")
        check((try? practiceText(.translate, .en, "you can stay", "fini dal chwe")) == nil &&
              (try? practiceText(.translate, .fr, "you can stay", "fiyye dal chwe")) == nil &&
              (try? practiceText(.polish, .en, "I can come quand tu as fini", "quand tu as fini, fik teje")) == nil,
              "Keep checking Arabizi ability even after a French clause")
        var settings = Preferences()
        settings.apiKey = "fixture-only"
        settings.myTexts = "never attach my saved examples"
        let client = AIClient(settings: settings, voice: sample())
        let lines: [Rehearsal.Line] = [.init(mine:false,text:"qué tal?"),.init(mine:true,text:"bien",assisted:true)]
        for action: Rehearsal.Help in [.partner, .translate, .polish, .ideas, .compare] {
            let input = Rehearsal.payload(action, scene:"a friend",language:.es,base:.en,lines:lines,
                                          draft:"my private draft",cues:[.lowercase])
            let request = try Rehearsal.direct(action,input:input,language:.es,base:.en,client:client)
            let data = request.httpBody!
            let body = try JSONSerialization.jsonObject(with:data) as! [String:Any]
            let raw = String(decoding:data,as:UTF8.self)
            check(request.url?.host == "api.openai.com" && request.value(forHTTPHeaderField:"Authorization") == "Bearer fixture-only"
                  && body["store"] as? Bool == false && body["model"] as? String == settings.modelName, "Practice uses configured OpenAI with storage disabled")
            check(!raw.contains(settings.apiKey) && !raw.contains(settings.myTexts) && !raw.contains("Grindr")
                  && raw.contains("assisted"), "No saved text, personal voice bank or credential in practice payload")
            if action == .partner || action == .ideas {
                check(!raw.contains("my private draft"), "Unsubmitted draft withheld")
            }
        }
        let sent = lines + lines + lines
        let last = Rehearsal.Line(mine:false,text:"late answer")
        let early = Rehearsal.payload(.compare,scene:"friend",language:.es,base:.en,lines:sent,draft:"bien",cues:[])
        let late = Rehearsal.payload(.compare,scene:"friend",language:.es,base:.en,lines:sent+[last],draft:"bien",cues:[])
        let history = late["history"] as? [[String:String]]
        check(history?.count == 6 && history == early["history"] as? [[String:String]],
              "Finish before or after their reply compares the same outgoing turn")
        let answer = ["text1":"¿a las 9?", "meaning1":"at 9?"]
        func read(_ result:[String:String], finish:String = "stop") throws -> [Rehearsal.Option] {
            let text = String(decoding: try JSONSerialization.data(withJSONObject:result),as:UTF8.self)
            let data = try JSONSerialization.data(withJSONObject:["choices":[["message":["content":text],"finish_reason":finish]]])
            return try Rehearsal.decode(data,action:.partner,language:.es,base:.en)
        }
        check(try read(answer) == [.init(text:"a las 9?",meaning:"at 9?")], "Preserve the meaning and strip generated opening marks")
        check(try read(["text1":"¡espera!\n¿en serio?\nno me lo creo", "meaning1":"wait, really, i can't believe it"]) ==
              [.init(text:"espera!\nen serio?\nno me lo creo", meaning:"wait, really, i can't believe it")],
              "Partner replies allow up to three newline-separated bubbles")
        check((try? read(["text1":"one\ntwo\nthree\nfour", "meaning1":"four lines"])) == nil,
              "Partner replies reject more than three bubbles")
        check((try? practiceText(.translate, .fr, "wait\nreally", "attends\nvraiment")) == nil,
              "Non-partner practice replies still reject newlines")
        check((try? read(answer,finish:"length")) == nil && (try? read(["text1":"a las 9?", "meaning1":""])) == nil,
              "Reject incomplete practice replies and missing translations")
    }

    static func main() async throws {
        try practiceChecks()
        try checkTypingStyle()
        try editChecks()
        try practicePreferenceChecks()
        arabiziChecks()
        check(VoiceBank.words("¿Tienes SITIO? 😈 qué") == ["tienes", "sitio", "😈", "que"],
              "Words are lowercased, accents folded, emoji kept")

        let bank = sample()
        let grindr = bank.pick(app: "Grindr", relation: "a guy on a dating app", context: ["Them: tienes sitio?"], closest: 2, typical: 1)
        check(grindr.closest.first?.m == "si\nven", "The closest moment comes first")
        check(grindr.closest.allSatisfy { $0.a == "Grindr" }, "Same app and kind of person beat a similar line from another chat")
        let mum = bank.pick(app: "WhatsApp", relation: "mum", context: ["Them: tienes sitio?"], closest: 1, typical: 1)
        check(mum.closest.first?.m == "yes hb", "A different person gets their own examples for the same words")
        check(bank.relationIndex("Mum") == 1 && bank.relationIndex("dating app") == 0 && bank.relationIndex(nil) == nil,
              "Kinds of people match loosely")

        let prompt = bank.voicePrompt(app: "Grindr", relation: "a guy on a dating app", context: ["Them: tienes sitio?"], closest: 2, typical: 1)
        check(prompt.contains("Them: tienes sitio?\nMe: si\nMe: ven"), "Examples show each of my messages on its own line")
        check(prompt.contains("- usually 2 words") && !prompt.contains("usually 3 words"), "The style card is this person's")

        check(VoiceBank.tidy("  si \nMe: ven\n[photo]\nme: [video]\n```\n") == "si\nven",
              "Replies drop media placeholders, Me: labels and code fences")

        let path = CommandLine.arguments.dropFirst().first ?? "PrivateData/app/VoiceBank.json"
        if let data = FileManager.default.contents(atPath: path) {
            let start = Date()
            let real = try? VoiceBank(data: data)
            let loaded = Date().timeIntervalSince(start)
            check(real != nil && (real?.examples.count ?? 0) > 1000, "The real bank loads (\(real?.examples.count ?? 0) examples)")
            if let real {
                let t = Date()
                let text = real.voicePrompt(app: "Grindr", relation: "dating app", context: ["Them: hola q tal", "Them: q buscas?"])
                let picked = Date().timeIntervalSince(t)
                print(String(format: "  load %.0f ms, pick %.0f ms, prompt %d characters", loaded * 1000, picked * 1000, text.count))
                check(loaded < 1.5 && picked < 0.3, "Loading and picking are fast enough for the keyboard")
                check(text.contains("Me: ") && text.count < 12_000, "The prompt has examples and stays small")
            }
        } else {
            print("SKIP real bank (no file at \(path))")
        }
        try await flowChecks()
        try await personChecks()
        learningChecks()
        try permissionChecks()
        print(failures == 0 ? "All voice checks passed." : "\(failures) voice check(s) failed.")
        exit(failures == 0 ? 0 : 1)
    }
}
