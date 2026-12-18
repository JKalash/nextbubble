import Foundation

/// Inspect the actual hosted request builder without credentials, network or iOS.
@main enum HostedInputChecks {
    static func main() throws {
        precondition(Bundle.main.object(forInfoDictionaryKey: "TranslateAccessGroup") == nil)
        let response = HTTPURLResponse(url: URL(string:"https://fixture.invalid/v1/assist")!,
                                       statusCode:503, httpVersion:nil, headerFields:nil)!
        do {
            try LiveService.check(response, Data(#"{"error":"allowance_unverified"}"#.utf8))
            preconditionFailure("An unverified allowance must stop this request")
        } catch let issue as TranslateIssue {
            precondition(issue.retryable && issue.message.contains("check your allowance"))
        }
        // The real keyboard should pause where the lesson does. Check this
        // before any credentials, provider request or usage record can exist.
        let pending = Conversation { _ in
            preconditionFailure("An isolated answer must not start a hosted request")
        }
        let answer = "yeah 😅"
        let prefs = Preferences(preferredLanguages: ["en", "es"])
        pending.reply(to: answer, with: prefs)
        precondition(pending.coachError == Conversation.missingQuestion && !pending.isBusy)
        let screen = try ChatCapture(title: "Sam", lines: [
            .init(speaker: .unknown, text: "omitted question"),
            .init(speaker: .them, text: answer)
        ]).reviewedForKeyboard()
        pending.reply(to: nil, using: screen.thread, with: prefs)
        precondition(pending.coachError == Conversation.missingQuestion && !pending.canRetry)
        precondition(pending.replyContext?.turns.map(\.text) == [answer])
        print("Isolated answers wait locally after copy or screenshot exclusions")
        try checkExcludedQuestion(pending,prefs)
        try checkBareAnswers(pending,prefs)
        checkMixedBubbles()
        try checkSplitBoundaries()
        var settings = Preferences()
        settings.myTexts = "sure\nabc@example.com\nHELLO\nma3 mum"
        settings.aboutMe = "excluded biography"
        var client = AIClient(settings: settings, voice: nil)
        let samples: [SavedChat.Wording] = [
            .init(id: UUID(), text: "7abibi kifik"),
            .init(id: UUID(), text: "token: excluded"),
            .init(id: UUID(), text: "email me at abc@example.com"),
            .init(id: UUID(), text: String(repeating: "👍🏽", count: 400))
        ]
        var saved = SavedChat(name:"Example")
        for sample in samples { saved.remember(sample) }
        client.approvedChat = saved
        for kind in ["reply", "guidance"] {
            let input = client.hostedInput(kind: kind, language: .es)
            precondition(input["examples"] as? [String] == ["sure", "[email]", "HELLO", "ma3 mum"])
            precondition(input["personal"] as? [String] == ["7abibi kifik", "email me at [email]"])
            let body = try JSONSerialization.data(withJSONObject: input)
            precondition(!String(decoding: body, as: UTF8.self).contains("excluded"))
        }
        checkImportedPreview(client)
        try checkAudience(client)
        try checkSplitWording()
        try checkReviewedMessageBudget()
        let plain = client.hostedInput(kind: "translation", language: .en, includeVoice: false)
        precondition(plain["personal"] == nil && plain["examples"] == nil)
        settings.myTexts = "ok\nAPI key:\nfictional\nsee u there"
        let old = AIClient(settings: settings, voice: nil)
        let draft = old.hostedInput(kind: "translation", language: .fr)
        precondition(draft["examples"] as? [String] == [])
        let lines = Array(repeating: String(repeating: "😆", count: 300), count: 40)
        settings.myTexts = lines.joined(separator: "\n")
        let heavy = AIClient(settings: settings, voice: nil).hostedInput(kind: "reply", language: .fr)
        precondition(heavy["examples"] as? [String] == Array(lines.prefix(10)))
        print("Hosted inputs passed for replies, guidance, incoming translation and outgoing drafts")
    }

    static func checkAudience(_ client: AIClient) throws {
        var profile = VoicePortrait()
        profile.contexts = [.init(id: "group_one", label: "Private audience label")]
        profile.moves = [.init(topic: "first", pattern: "Unscoped pattern"),
                         .init(topic: "second", pattern: "Scoped pattern", context: "group_one")]
        profile.examples = [.init(text: "fictional twin", language: "en", context: "group_one", shows: ["second"])]
        var chat = SavedChat(name: "Private audience label")
        let oldData = try JSONEncoder().encode(chat)
        let old = try JSONDecoder().decode(SavedChat.self, from: oldData)
        precondition(old.audience == nil && profile.audience(for: old) == nil)
        chat.audience = .init(seed: profile.seed, id: "group_one")
        let assigned = try JSONDecoder().decode(SavedChat.self, from: JSONEncoder().encode(chat))
        var request = client
        func fields() -> AIClient.Object {
            var value: AIClient.Object = ["language":"en"]
            request.attach(profile, to: &value, mixed: false, text: "hello")
            return value
        }
        request.approvedChat = nil
        precondition(fields()["voiceTwins"] == nil)
        request.approvedChat = assigned
        precondition(fields()["voiceTwins"] as? [String] == ["fictional twin"])
        precondition((fields()["voicePatterns"] as? [String])?.count == 2)
        let body = String(decoding: try JSONSerialization.data(withJSONObject: fields()), as: UTF8.self)
        for secret in [chat.name, chat.id.uuidString, "group_one", profile.seed] {
            precondition(!body.contains(secret))
        }
        request.tryBubbleprint = true
        precondition(fields()["voiceTwins"] == nil)
        request.tryBubbleprint = false
        chat.audience = nil
        request.approvedChat = chat
        precondition(fields()["voiceTwins"] == nil)
        var other = VoicePortrait()
        other.contexts = profile.contexts
        precondition(other.audience(for: assigned) == nil)
        profile.contexts = []
        precondition(profile.audience(for: assigned) == nil)
        print("Saved audiences apply only to an explicit chat and its matching profile")
    }

    static func checkImportedPreview(_ client: AIClient) {
        var preview = client
        var print = VoicePortrait()
        print.enabled = false
        print.moves = [.init(topic: "first", pattern: "You open with a pause.", evidence: "never share this")]
        print.examples = [.init(text: "fictional twin", language: "en", shows: ["first"]),
                          .init(text: "private example", language: "en", shows: ["first"], real: true)]
        preview.previewBubbleprint = print
        var ordinary = preview.hostedInput(kind: "translation", language: .en)
        preview.addStyle(to: &ordinary)
        precondition(ordinary.keys.sorted() == ["kind", "language", "primary"])
        preview.tryBubbleprint = true
        var trial = preview.hostedInput(kind: "translation", language: .en)
        trial["tryBubbleprint"] = true
        preview.addStyle(to: &trial, text: "am I late?")
        precondition(trial["voicePatterns"] as? [String] == ["You open with a pause."])
        precondition(trial["voiceTwins"] as? [String] == ["fictional twin"])
        precondition(trial["personal"] == nil && trial["examples"] == nil && trial["styleHints"] == nil)
        precondition(preview.previewBubbleprint?.enabled == false && preview.editMemory == nil)
        let reply = preview.hostedInput(kind: "reply", language: .en)
        precondition(reply["voicePatterns"] == nil && reply["voiceTwins"] == nil)
    }

    static func checkReviewedMessageBudget() throws {
        // Each family has seven Unicode scalars but occupies one character.
        let row = String(repeating:"👩‍👩‍👧‍👦", count:570) + " after 8pm"
        precondition(row.unicodeScalars.count == 4_000)
        var shot = ChatCapture(title:"Plans", lines:(0..<7).map { _ in
            .init(speaker:.them,text:row)
        })
        precondition((try? shot.reviewedForKeyboard()) == nil)
        shot.lines[0].speaker = .unknown
        let accepted = try shot.reviewedForKeyboard()
        let context = AIClient.ReplyContext(accepted.thread,language:.en)
        precondition(context.turns.count == 6 && context.omitted == 0)
        precondition(context.turns.allSatisfy { $0.text == row })
        shot.lines[1].text = String(repeating:"a" + String(repeating:"\u{0301}",count:10), count:550)
        precondition((try? shot.reviewedForKeyboard()) == nil)
        print("Review requires all included messages to fit without clipping")
    }

    static func checkSplitWording() throws {
        let safe = ["omw 7abibi", "meet at 7:15"]
        func examples(_ rows: [String]) -> [SavedChat.Wording] {
            rows.map { .init(id: UUID(), text: $0) }
        }
        let cases = [
            ["API key:", "fictionalValue"], ["pass\u{200B}word:", "fictionalValue"],
            ["access", "token:", "fictionalValue"], ["código:", "fictionalValue"],
            ["12", "34", "56"], ["bearer", "fictionalValue"],
            ["contraseña:", "fictionalValue"], ["\u{FF21}PI key：", "fictionalValue"]
        ]
        for rows in cases {
            var client = AIClient(settings: Preferences(), voice: nil)
            var chat = SavedChat(name:"Example")
            for sample in examples([safe[0]] + rows + [safe[1]]) { chat.remember(sample) }
            client.approvedChat = chat
            for kind in ["translation", "reply", "guidance"] {
                let input = client.hostedInput(kind: kind, language: .es)
                precondition(input["personal"] as? [String] == safe, "Split private wording reached the hosted request")
            }
            precondition(VoiceLearning.promptSection(client.learned).suffix(2) == safe.map { "- " + $0 }[...])
            precondition(VoiceLearning.promptSection(client.learned).count == 4)
        }
        // The label may be older than the eight examples selected for a request.
        let tail = Array(repeating: safe[0], count: 7)
        precondition(VoiceLearning.personalExamples(examples(["token:", "fictionalValue"] + tail)) == tail)
        precondition((try? VoiceLearning.checkedWording("API key:")) == nil)
        precondition(VoiceLearning.personalExamples(examples(["otp: fictional", "omw 7abibi"])) == [safe[0]])
        precondition(VoiceLearning.personalExamples(examples(["ma ra7 2e2dar abel l 8", "dont wait 3layye"])).count == 2)
        print("Split private examples stay out of hosted inputs and direct prompts")
    }

    @MainActor static func checkBareAnswers(_ chat: Conversation, _ prefs: Preferences) throws {
        for answers in [["yeah 😅", "ok"], ["sí", "vale", "claro"], ["maybe", "👍🏻", "ok"], ["yeah", "😅"]] {
            let rows = answers.map { ChatCapture.Line(speaker:.them,text:$0) }
            let bare = ChatCapture(title:"Example", lines:rows, clearSharedScreen:true)
            precondition(bare.needsQuestion && !bare.canSuggestAutomatically, "Multiple bare answers still need the question")
            let full = ChatCapture(title:"Example", lines:[
                .init(speaker:.me,text:"should I cancel my ticket?"),
                .init(speaker:.me,text:"should I tell the host?")
            ] + rows, clearSharedScreen:true)
            precondition(!full.needsQuestion)
            let excluded = try full.forShare(excluding:[full.lines[1].id], allowAutomatic:true).reviewedForKeyboard()
            let saved = try JSONDecoder().decode(ChatThread.self, from:JSONEncoder().encode(excluded.thread))
            for thread in [bare.thread, saved] {
                chat.reply(to:nil, using:thread, with:prefs)
                chat.requestGuidance()
                chat.retryApprovedContext()
                precondition(chat.coachError == Conversation.missingQuestion && !chat.isBusy && !chat.canRetry)
            }
        }
        for detail in ["yes at six", "no", "ok but tomorrow", "📍", "yeah 🕗"] {
            let shot = ChatCapture(title:"Example",lines:[.init(speaker:.them,text:detail), .init(speaker:.them,text:"yes")])
            precondition(!shot.needsQuestion)
        }
        print("Bare answer runs cannot bypass missing context or reconnect a removed question")
    }

    @MainActor static func checkExcludedQuestion(_ chat: Conversation, _ prefs: Preferences) throws {
        let shot = ChatCapture(title:"Example",lines:[
            .init(speaker:.me,text:"should I cancel the trip?"),
            .init(speaker:.them,text:"yes"),
            .init(speaker:.me,text:"private question"),
            .init(speaker:.them,text:"yeah 😅")
        ],clearSharedScreen:true)
        let filtered = try shot.forShare(excluding:[shot.lines[2].id],allowAutomatic:true)
        let reviewed = try filtered.reviewedForKeyboard()
        precondition(reviewed.needsQuestion && !reviewed.canSuggestAutomatically)
        let saved = try JSONDecoder().decode(SavedChat.self,from:JSONEncoder().encode(reviewed.conversationToKeep()!))
        precondition(saved.thread.turns.last?.gapBefore == true)
        for copy in [nil, "yeah 😅"] {
            chat.reply(to:copy,using:saved.thread,with:prefs)
            precondition(chat.coachError == Conversation.missingQuestion && !chat.canRetry)
        }
        let visible = ChatCapture(title:"Example",lines:reviewed.lines)
        precondition(!visible.needsQuestion)
        precondition(CaptureContinuation.suggestedChat(for:visible,among:[saved]) == nil)
        var extended = visible
        extended.lines.append(.init(speaker:.them,text:"new line"))
        precondition(CaptureContinuation.build(archive:saved.thread,capture:extended).outcome == .noReliableOverlap)
        let unrelated = try shot.forShare(excluding:[shot.lines[1].id],allowAutomatic:false)
        precondition(!unrelated.needsQuestion)
        print("A removed question stays missing after review, Keep and copying the same answer")
    }

    @MainActor static func checkSplitBoundaries() throws {
        func shot(_ lines: [String]) -> ChatCapture {
            ChatCapture(title:"Example",lines:lines.map { .init(speaker:.them,text:$0) })
        }
        func request(_ thread: ChatThread) -> AIClient.ReplyContext {
            AIClient.ReplyContext(thread,language:.en)
        }
        let split = shot(["Please don't", "contact me again"])
        let chat = Conversation { _ in preconditionFailure("An explicit stop must stay on the phone") }
        let prefs = Preferences(preferredLanguages:["es"])
        chat.reply(to:nil,using:split.thread,with:prefs)
        chat.retryApprovedContext()
        chat.requestGuidance()
        chat.refine("please try again")
        precondition(chat.coaching?.replies.isEmpty == true && chat.coaching?.read.contains("escribirle") == true)
        precondition(!chat.isBusy && !chat.canRetry && chat.replyContext == nil)
        // A complete boundary can span multiple adjacent messages. A quotation,
        // temporary limit or question still needs the wider conversation.
        for (reader, parts, cue, report) in [
            (ChatLanguage.fr, ["ne m’écris", "plus"], "ne plus", "elle m’a dit"),
            (.it, ["non scrivermi", "più"], "non scrivere", "mi ha detto"),
            (.pt, ["não me mande", "mensagens mais"], "mensagens", "ela me disse"),
            (.de, ["bitte schreib", "mir nicht mehr"], "Nachrichten", "er hat gesagt")
        ] {
            let context = request(shot(parts).thread)
            let advice = context.localAdvice(primary: reader)
            precondition(advice?.replies.isEmpty == true && advice?.read.contains(cue) == true)
            precondition(!request(shot([report] + parts).thread).explicitStop)
            precondition(!LanguageDetector.explicitStop(parts.joined(separator: " ") + "?"))
            precondition(!LanguageDetector.explicitStop(parts.joined(separator: " ") + " 18:00"))
        }
        precondition(!LanguageDetector.explicitStop("non scrivermi più tardi"))
        precondition(!LanguageDetector.explicitStop("ne m’écris plus ce soir"))
        precondition(!LanguageDetector.explicitStop("schreib mir nicht mehr heute"))
        precondition(!LanguageDetector.explicitStop("não me mande mensagens mais tarde"))
        let saved = try JSONDecoder().decode(ChatThread.self,from:JSONEncoder().encode(split.thread))
        precondition(request(saved).explicitStop)
        chat.draftGroupRequest(from:saved,with:prefs)
        precondition(chat.coaching?.replies.isEmpty == true && !chat.isBusy)
        let first = saved.prefix(1)
        precondition(!AIClient.ReplyContext(first,language:.en,latest:"contact me again").explicitStop)
        precondition(!AIClient.ReplyContext(saved,language:.en,screenTurns:1).explicitStop)
        let later = shot(["contact me again"])
        precondition(!AIClient.ReplyContext(saved,language:.en,reviewedScreen:later.thread).explicitStop)
        precondition(request(shot(["no", "no me escribas más"]).thread).explicitStop)
        precondition(request(shot(["we're done", "please stop messaging me"]).thread).explicitStop)
        for parts in [["we’re done", "please don’t", "contact me again"],
                      ["no gracias", "por favor", "no me escribas", "más"],
                      ["I already said", "leave me alone"],
                      ["I told you", "stop texting me"],
                      ["please don’t", "ever", "contact me again"],
                      ["I said “goodbye”", "stop texting me"],
                      ["we spoke about what she said yesterday", "please don't", "text me"],
                      [String(repeating:"x", count:200), "stop texting", "me"]] {
            let captured = shot(parts).thread
            precondition(request(captured).explicitStop, "An unrelated earlier bubble cannot hide a split stop")
            chat.reply(to:nil, using:captured, with:prefs)
            chat.refine("Ask to make plans")
            chat.requestGuidance()
            precondition(chat.coaching?.replies.isEmpty == true && !chat.isBusy && !chat.canRetry)
        }
        for parts in [["he wrote", "please don’t", "contact me again"],
                      ["he said", "please", "stop messaging me"],
                      ["they", "wrote", "please don't", "text me again"],
                      ["don’t", "stop texting", "me"],
                      ["he said:", "stop messaging me"], ["don’t", "stop texting me"],
                      ["me dijo", "no me escribas más"],
                      ["don’t", "contact me again?"], ["do not", "text me until 5"],
                      ["no quiero que", "me escribas más tarde"], ["no dejes", "de escribirme"]] {
            precondition(!request(shot(parts).thread).explicitStop)
        }
        // Preserve the entire exchange for interpretation when the prefix
        // negates the words or attributes them to another speaker.
        let qualified = [
            ["please don’t ever", "stop texting me"],
            ["do", "not", "ever", "stop", "messaging me"],
            ["I never said", "leave me alone"],
            ["I didn’t", "tell", "you", "please", "stop messaging me"],
            ["I didn't   mean", "stop contacting me"],
            ["I didn’t", "say", "stop messaging me"],
            ["she asked me to tell him", "stop messaging me"],
            ["they told her:", "please", "stop contacting me"],
            ["she said", "“", "leave me alone"],
            ["this was the exact message: «", "no me escribas más"],
            ["yo nunca dije", "déjame en paz"],
            ["ella le dijo que", "no me escribas más"]
        ]
        let misread = qualified.filter { parts in
            let context = request(shot(parts).thread)
            return context.localAdvice(primary:.en) != nil || context.turns.map(\.text) != parts
        }
        precondition(misread.isEmpty, "Qualified requests misread as direct stops: \(misread)")
        var interrupted = shot(["please don't","private","contact me again"])
        interrupted.lines[1].speaker = .me
        precondition(!request(interrupted.thread).explicitStop)
        interrupted.lines[1].speaker = .unknown
        precondition(!request(interrupted.thread).explicitStop)
        let excluded = try interrupted.reviewedForKeyboard()
        let stored = try JSONDecoder().decode(ChatThread.self,from:JSONEncoder().encode(excluded.thread))
        precondition(!request(stored).explicitStop)
        let privateFirst = shot(["private", "please don’t", "contact me again"])
        let filtered = try privateFirst.forShare(excluding:[privateFirst.lines[0].id], allowAutomatic:false)
        let retained = try filtered.reviewedForKeyboard()
        precondition(request(retained.thread).explicitStop)
        let twoGaps = shot(["please don’t","private one","private two","contact me again"])
        let firstGap = try twoGaps.forShare(excluding:[twoGaps.lines[1].id], allowAutomatic:false)
        let secondGap = try firstGap.forShare(excluding:[twoGaps.lines[2].id], allowAutomatic:false)
        let encoded = try JSONEncoder().encode(secondGap)
        let payload = String(decoding:encoded,as:UTF8.self)
        precondition(!payload.contains("private") && !payload.contains(twoGaps.lines[2].id.uuidString))
        let reloaded = try JSONDecoder().decode(ChatCapture.self,from:encoded)
        precondition(!request(reloaded.thread).explicitStop)
        var legacy = ChatThread()
        for turn in split.thread.turns {
            legacy.add(turn.speaker,turn.text,language:nil,now:split.capturedAt)
        }
        precondition(!request(legacy).explicitStop)
        precondition(AIClient.ReplyContext(legacy,language:.en,reviewedScreen:split.thread).explicitStop)
        let original = ChatCapture(title:"Example",lines:[
            .init(speaker:.me,text:"could we talk about yesterday?"), .init(speaker:.them,text:"please don’t")])
        var extended = original
        extended.lines.append(.init(speaker:.them,text:"contact me again"))
        let joined = CaptureContinuation.build(archive:original.thread,capture:extended)
        precondition(joined.outcome == .extended(added:1) && request(joined.thread).explicitStop)
        print("Split stop requests respect review, copy, exclusion, speaker and saved-chat boundaries")
    }

    static func checkMixedBubbles() {
        let captured = Date(timeIntervalSince1970: 1_800_000_000)
        func context(_ rows: [(ChatCapture.Speaker, String)], screen: Int? = nil,
                     latest: String? = nil) -> AIClient.ReplyContext {
            let capture = ChatCapture(title:nil, lines:rows.map { .init(speaker:$0.0, text:$0.1) }, capturedAt:captured)
            return AIClient.ReplyContext(capture.thread, language:.en, latest:latest, screenTurns:screen)
        }
        let first = "ma ra7 2e2dar abel l 8"
        let second = "dont wait 3layye"
        let split = context([(.them,first), (.them,second)])
        precondition(split.mixed && split.turns.map(\.text) == [first,second])
        precondition(context([(.them,first + ", " + second)]).mixed)
        precondition(context([(.them,"kifak"), (.them,"shu")]).mixed)
        precondition(context([(.them,first), (.them,"commencez sans moi")]).mixed)
        precondition(context([(.them,"old message"), (.them,first), (.them,second)],screen:2).mixed)
        precondition(!context([(.them,first), (.them,second)],screen:1).mixed)
        precondition(!context([(.them,first)],latest:second).mixed)
        precondition(!context([(.them,first), (.me,"ok"), (.them,second)]).mixed)
        precondition(!context([(.me,first), (.them,second)]).mixed)
        precondition(!context([(.them,"7abibi"), (.them,"did you find the book?")]).mixed)
        precondition(!context([(.them,"3am"), (.them,"meet at 8")]).mixed)
        precondition(!context([(.them,first), (.unknown,"excluded"), (.them,second)]).mixed)
        var archive = ChatThread()
        archive.add(.them,first,language:nil,now:captured)
        archive.add(.them,second,language:nil,now:captured.addingTimeInterval(3600))
        precondition(!AIClient.ReplyContext(archive,language:.en).mixed)
        print("Mixed speech respects speaker, screenshot, archive and copy boundaries")
    }
}
