import CoreGraphics
import Foundation

private final class StubHTTP: URLProtocol {
    static var respond: ((URLRequest) throws -> (Int, Data))?
    static var delayDelivery: ((Int, @escaping () -> Void) -> Bool)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data) = try Self.respond!(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            let deliver = { [self] in
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            }
            if Self.delayDelivery?(code, deliver) != true { deliver() }
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

@main
struct CoreChecks {
    static func check(_ condition: Bool, _ label: String) {
        precondition(condition, label)
        print("PASS  " + label)
    }

    static func body(of request: URLRequest) throws -> [String: Any] {
        var bytes = request.httpBody ?? Data()
        if bytes.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read < 0 { throw stream.streamError ?? TranslateIssue("Request body read failed") }
                if read == 0 { break }
                bytes.append(contentsOf: buffer.prefix(read))
            }
        }
        guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw TranslateIssue("Expected a JSON body")
        }
        return object
    }

    static func messages(_ request: URLRequest) throws -> [[String: String]] {
        try body(of: request)["messages"] as! [[String: String]]
    }

    static func envelope(_ payload: Any) throws -> Data {
        let content = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
        return try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
    }

    static func rejected(_ label: String, contains hint: String, _ operation: () async throws -> Void) async {
        do { try await operation(); preconditionFailure(label) }
        catch { check(error.localizedDescription.localizedCaseInsensitiveContains(hint), label) }
    }

    static let stream = Data("""
    data: {"choices":[{"delta":{"content":"Fancy "}}]}

    data: {"choices":[{"delta":{"content":"a drink?"}}]}

    data: {"choices":[{"delta":{},"finish_reason":"stop"}]}

    data: [DONE]

    """.utf8)

    static let coachRows: [[String: String]] = [
        ["style": "Keep it flowing", "reply": "¿Dónde?", "meaning": "Where?"],
        ["style": "Flirt more", "reply": "Contigo, lo que sea 😏", "meaning": "With you, anything 😏"],
        ["style": "Move to meeting", "reply": "¿Te paso a buscar en una hora?", "meaning": "Pick you up in an hour?"]
    ]
    static let coachPayload: [String: Any] = [
        "read": "Flirty and interested; he wants to meet.", "next_move": "Suggest a time tonight.", "replies": coachRows
    ]

    // MARK: Settings

    static func checkSettings() throws {
        let spanish = Preferences(preferredLanguages: ["es-419", "es-MX", "en-GB"])
        check(spanish.pair == [.es, .en], "A Spanish device starts in Spanish, skipping duplicate regional variants")
        check(Preferences(preferredLanguages: ["ar-ES", "fr-CA", "it-IT"]).pair == [.fr, .it],
              "Language preference order wins over region and unsupported languages are skipped")
        check(Preferences(preferredLanguages: ["pt_BR", "de-CH"]).pair == [.pt, .de],
              "Locale identifiers accept underscore and hyphen separators")
        check(Preferences(preferredLanguages: ["it-Latn-IT"]).pair == [.it, .en],
              "Script subtags do not need a language setting")
        check(Preferences(preferredLanguages: ["de-DE"]).pair == [.de, .en],
              "A single supported language keeps a distinct fallback")
        check(Preferences(preferredLanguages: ["ar-LB", "ja-JP"]).primary == .en,
              "No supported language falls back to English")
        check(Preferences().pair == Preferences(preferredLanguages: Locale.preferredLanguages).pair,
              "New settings follow device preferences")
        var chosen = Preferences()
        chosen.setExplanationLanguage(.en, preferredLanguages: ["es-MX", "en-US"])
        check(chosen.pair == [.en, .es], "An English override on a Spanish phone keeps Spanish available")
        chosen.setExplanationLanguage(.es, preferredLanguages: ["en-US", "es-MX"])
        chosen.myTexts = "fictional wording"
        chosen.setAutomaticReplies(true, pasteboardVersion: 17)
        let manual = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(chosen))
        check(manual.pair == [.es, .en] && manual.followsDeviceLanguage == false, "Saved Spanish override survives reload")
        let fresh = manual.newProfileLanguage
        check(fresh?.primary == .es && fresh?.automaticReplies == nil && fresh?.myTexts == "",
              "Choosing Spanish before sign-in transfers only the language")
        chosen.setExplanationLanguage(nil, preferredLanguages: ["fr-FR", "it-IT"])
        check(chosen.pair == [.fr, .it] && chosen.newProfileLanguage == nil, "Automatic restores the preferred order")
        let automatic = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(chosen))
        check(automatic.pair == Preferences().pair && automatic.followsDeviceLanguage == true,
              "Automatic follows later changes to iPhone languages")
        let persisted = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"primary":"pt","partner":"it","automaticScreenshotsSince":"invalid"}"#.utf8))
        check(persisted.pair == [.pt, .it] && persisted.automaticScreenshotsSince == nil,
              "A saved language pair survives an unreadable screenshot permission")
        var prefs = Preferences(preferredLanguages: ["en-US", "es-ES"])
        check(prefs.primary == .en && prefs.partner == .es, "English and Spanish fixture")
        check(prefs.mode == .conversation && !prefs.plansReplies && prefs.spanish == .match && prefs.modelName == "gpt-6-luna",
              "General conversation with one reasoning call is the default")
        prefs.apiKey = "fixture"
        prefs.aboutMe = "32, Eixample, can host"
        let stored = try JSONEncoder().encode(prefs)
        check(try JSONDecoder().decode(Preferences.self, from: stored) == prefs, "Settings persistence format round trip")
        let legacy = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"primary":"en","partner":"es","apiKey":"fixture"}"#.utf8))
        check(legacy.apiKey == "fixture" && legacy.clipboardOptInChangeCount == nil && legacy.previewDrafts == nil
              && legacy.mode == .conversation && legacy.aboutMe.isEmpty && legacy.plannerModelName == "gpt-6.1-terra"
              && !legacy.plansReplies, "Earlier settings pick up the general keyboard defaults")
        let stock = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"model":"gpt-5.4-mini","plannerModel":"gpt-5.4"}"#.utf8))
        check(stock.modelName == "gpt-6-luna" && !stock.plansReplies, "Stock pair upgrades without enabling clipboard access")
        let custom = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"model":"ft:private","plannerModel":"gpt-5.4"}"#.utf8))
        check(custom.modelName == "ft:private" && custom.plannerModelName == "gpt-5.4" && custom.plansReplies,
              "Custom planner/writer pairing survives upgrade")
        check(prefs.automaticDraftDirection(for: "shu 3am ta3mel", chatLanguage: .es) == nil,
              "A mixed draft is not assumed to be a request to translate English")
        let retiredMode = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"mode":{"name":"Grindr – meet up","goal":"g","style":"s","rules":"r","replyStyles":["a","b","c"]}}"#.utf8))
        check(retiredMode.mode == .conversation, "The retired preset falls back to general conversation")
        var oldDefault = prefs
        oldDefault.automaticTranslation = false
        oldDefault.clipboardOptInChangeCount = 21
        oldDefault.thinkFirst = false
        check(!oldDefault.translatesAutomatically && !oldDefault.plansReplies, "An explicit off setting wins")
        var oldClipboard = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"automaticTranslation":true,"clipboardOptInChangeCount":21}"#.utf8))
        check(oldClipboard.translatesAutomatically && !oldClipboard.suggestsRepliesAutomatically,
              "Earlier automatic translation permission does not enable automatic replies")
        oldClipboard.setAutomaticReplies(true, pasteboardVersion: 32)
        check(oldClipboard.automaticScreenshotsSince == nil,
              "Clipboard consent never grants permission to use screenshots automatically")
        let optIn = Date(timeIntervalSinceReferenceDate: 12345)
        check(oldClipboard.automaticSelections != true, "Clipboard opt-in does not share selections")
        oldClipboard.automaticSelections = true
        oldClipboard.automaticScreenshotsSince = optIn
        oldClipboard.setAutomaticReplies(true, pasteboardVersion: 35)
        let autoReply = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(oldClipboard))
        check(autoReply.suggestsRepliesAutomatically && autoReply.clipboardOptInChangeCount == 32,
              "Opt-in stores the clipboard baseline without moving it during later setup visits")
        check(autoReply.automaticScreenshotsSince == optIn, "Separate screenshot opt-in survives a settings round trip")
        check(autoReply.automaticSelections == true, "Selection opt-in survives a settings round trip")
        oldClipboard.setAutomaticReplies(false, pasteboardVersion: 35)
        check(oldClipboard.automaticSelections != true, "Tap-only resets selection sharing")
        check(oldClipboard.automaticScreenshotsSince == nil, "Tap-only mode revokes automatic screenshot use")
        check(!oldClipboard.suggestsRepliesAutomatically && !oldClipboard.translatesAutomatically &&
              oldClipboard.clipboardOptInChangeCount == nil, "Tap-only mode disables background clipboard use")
        check(prefs.automaticDraftDirection(for: "See you at the cafe tomorrow", chatLanguage: nil) == nil,
              "No outgoing translation without a known conversation language")
        check(prefs.automaticDraftDirection(for: "See you at the cafe tomorrow", chatLanguage: .es) == Direction(from: .en, to: .es),
              "Automatic drafts use the language of the current conversation")
        check(prefs.automaticDraftDirection(for: "Nos vemos mañana en la estación", chatLanguage: .es) == nil,
              "A draft already in the chat's language is left alone")
        prefs.model = "voice-model"
        prefs.plannerModel = "  gpt-5.4-2026-03-05  "
        prefs.thinkFirst = true
        let configured = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        check(configured.modelName == "voice-model" && configured.plannerModelName == "gpt-5.4-2026-03-05"
              && configured.thinkFirst == true, "Separate model IDs and the Think first default round trip")
        let damaged = try JSONDecoder().decode(Preferences.self,
            from: Data(#"{"primary":"es","partner":"es","mode":{"name":1},"model":"  "}"#.utf8))
        check(damaged.partner == .en && damaged.mode == .conversation && damaged.modelName == Preferences.defaultModel,
              "Damaged settings fall back to safe defaults")
        var mode = ChatMode.conversation
        mode.replyStyles = ["Friendly", "  "]
        check(mode.threeStyles == ["Friendly", "Natural", "Warmer"], "Always exactly three reply styles")
    }

    // MARK: Direction detection

    static func checkDetection() {
        let prefs = Preferences(preferredLanguages: ["en-US", "es-ES"])
        let spanish = Preferences(preferredLanguages: ["es-ES"])
        check(spanish.direction(for: "Where do you want to meet tomorrow?", origin: .incoming)
              == Direction(from: .en, to: .es), "A Spanish speaker understands an English invitation")
        check(spanish.automaticDraftDirection(for: "Nos vemos mañana en la estación", chatLanguage: .en)
              == Direction(from: .es, to: .en), "A Spanish draft follows an established English chat")
        check([" yeah! ", "YEP", "ok…", "¡Sí!", "D’accord", "va bene", "sim", "ja"].allSatisfy(LanguageDetector.needsEarlierMessage),
              "A bare acknowledgement can ask for its missing question")
        check(!["yeah at six", "yes please stop contacting me", "no", "ok don't wait", "yeah\n8pm",
                "7abibi", "shu", "Ana", "ok تمام", "si vienes", "yesterday", "@okay", "ok 1234"]
              .contains(where: LanguageDetector.needsEarlierMessage),
              "Do not replace an actual response, boundary, mixed chat or code with a context prompt")
        check(LanguageDetector.confidentLanguage(in: "yeah") == nil &&
              prefs.direction(for: "yeah", origin: .incoming, theirs: .es).from == .es,
              "An isolated acknowledgement does not switch the language of a confirmed conversation")
        check(["7abibi", "habibi", "شو", "بكرا بعد الظهر", "okay بكرا"].allSatisfy {
            LanguageDetector.confidentLanguage(in: $0) == nil
        }, "An isolated Arabizi cue or Arabic script does not identify a Latin language")
        check(["بكرا", "habibi ❤️", "7abibi"].allSatisfy {
            prefs.automaticDraftDirection(for: $0, chatLanguage: .es) == nil
        }, "Arabic script or a single cue is never auto-translated as if it were an English draft")
        func from(_ text: String, _ origin: InputOrigin, theirs: ChatLanguage? = nil) -> ChatLanguage {
            prefs.direction(for: text, origin: origin, theirs: theirs).from
        }
        check(from("OK", .incoming) == .en && from("OK", .writing) == .en, "Ambiguous short message fallback")
        check(from("¿Dónde quieres tomar un café mañana?", .writing) == .es, "Spanish detected locally")
        check(from("Where would you like to meet tomorrow?", .incoming) == .en, "English detected locally")
        check(from("hola guapo", .writing) == .es && from("dnd estas", .writing) == .es, "Short Spanish chat lines")
        check(from("where u at", .incoming) == .en && from("wyd", .incoming) == .en, "English texting shorthand")
        check(from("jajaja q rico 😘", .writing) == .es, "Spanish laughter and shorthand")
        check(from("nice", .incoming, theirs: .en) == .en && from("lol", .incoming, theirs: .es) == .es,
              "Unclear messages follow the language they've been using")
        check(prefs.direction(for: "¿Te apetece?", origin: .incoming) == Direction(from: .es, to: .en),
              "Translate to my language from a detected incoming message")
        let french = "Est-ce que tu veux prendre un café avec moi demain ?"
        let english = "I can make it after work tomorrow"
        check(spanish.direction(for: english, origin: .writing, theirs: .fr) == Direction(from: .en, to: .fr)
              && spanish.automaticDraftDirection(for: english, chatLanguage: .fr) == Direction(from: .en, to: .fr),
              "An English draft in a French chat goes to French even for a Spanish speaker")
        check(spanish.direction(for: french, origin: .writing, theirs: .en) == Direction(from: .fr, to: .en)
              && spanish.automaticDraftDirection(for: french, chatLanguage: .en) == Direction(from: .fr, to: .en),
              "Switching back to an English chat updates the target for a French draft")
        check(spanish.automaticDraftDirection(for: french, chatLanguage: .fr) == nil
              && spanish.direction(for: french, origin: .writing, theirs: .fr) == Direction(from: .fr, to: .es),
              "Already French stays untouched unless the user asks for a translation back into Spanish")
        check(spanish.direction(for: english, origin: .incoming, theirs: .fr) == Direction(from: .en, to: .es)
              && spanish.direction(for: english, origin: .writing, theirs: nil) == Direction(from: .en, to: .es)
              && spanish.direction(for: english, origin: .writing, theirs: .es) == Direction(from: .en, to: .es),
              "Incoming messages and drafts without a foreign chat retain their original routing")
        check(["OK", "wyd", english + ". Nos vemos mañana en la estación", "habibi ❤️"].allSatisfy {
            spanish.automaticDraftDirection(for: $0, chatLanguage: .fr) == nil
        }, "Uncertain or mixed drafts require an explicit action")
        check(prefs.direction(for: french, origin: .incoming) == Direction(from: .fr, to: .en),
              "A clear message can identify a supported language outside the saved pair")
        check(prefs.direction(for: "Where would you like to meet tomorrow?", origin: .writing, theirs: .fr)
              == Direction(from: .en, to: .fr), "Outgoing translation uses the known chat language")
        check(prefs.direction(for: "OK", origin: .incoming, theirs: .fr) == Direction(from: .fr, to: .en),
              "An ambiguous reply uses the known chat language outside the saved pair")
    }

    // MARK: Clipboard and edits

    static func checkClipboardAndDrafts() async throws {
        for blocked in ["123 456", "mira https://example.com/a", "example.com", "AB12CD", "use code AB12CD", "OTP: Secret"] {
            check(!ClipboardFilter.allows(blocked), "Skip link or code on automatic paste")
        }
        check(ClipboardFilter.privateExampleIndices(["code de", "vérification", "soleil", "ok"]) == IndexSet(integersIn: 0...2),
              "Exclude the split sign-in code but keep the following chat")
        for secret in ["code d’accès : soleil", "codice di sicurezza: luna", "Bestätigungscode: Rose",
                       "código de verificação: praia", "password: mint canoe", "La contraseña es canela", "le mot de passe : bonjour",
                       "Use the code 12\n34", "Code 1 2 3 4", "pin: abc", "Here's mine\nABCDEFGHI",
                       "ABCDEF\nwhat do you think?", "Contrase\u{200B}ña: galleta",
                       "here is the token\nexamplelongsyntheticcredential", "API_KEY＝pretend",
                       "il codice OTP è qui", "Verifi\u{2060}cation\ncode", "código de acceso",
                       "Here are the numbers ١٢–٣٤", "yalla kifak token: invented",
                       "Bearer purelyfictional", "dein Passwort ist erfunden", "a senha: exemplo"] {
            check(!ClipboardFilter.allows(secret), "Skip a sensitive value even across line breaks or formatting")
        }
        check(!ClipboardFilter.allows(String(repeating: "a\u{301}", count: 3001)),
              "Avoid sending text beyond the provider’s Unicode scalar limit")
        for ordinary in ["¿Te apetece tomar algo?", "let’s meet at 7:15", "ma3 mum",
                         "meet at gate 8\nbring a friend", "can you pin the place?", "secret santa!",
                         "Yalla, on se voit demain bas mesh abel l 6", "see you at 3pm"] {
            check(ClipboardFilter.allows(ordinary), "Permit ordinary conversation")
        }

        let id = UUID()
        let draft = DraftExcerpt(document: id, before: "previous line\nhola", selected: nil, after: "!")
        check(draft.source == "hola", "Unselected translation uses only the visible line before the caret")
        check(try draft.deletionsBeforeInsert(current: draft, pasted: false) == 4, "Replace only the displayed suffix")
        check(try draft.deletionsBeforeInsert(current: draft, pasted: true) == 0, "Clipboard translation preserves a draft")
        let emoji = DraftExcerpt(document: id, before: "hola guapo 😘", selected: nil, after: "")
        check(try emoji.deletionsBeforeInsert(current: emoji, pasted: false) == 12, "Drafts with emoji can be replaced")
        let selection = DraftExcerpt(document: id, before: "hello", selected: "¿qué tal? 😘", after: "bye")
        check(selection.source == "¿qué tal? 😘", "Selection takes priority and preserves emoji")
        check(try selection.deletionsBeforeInsert(current: selection, pasted: false) == 0, "Selection uses one replacement edit")
        let highlighted = DraftExcerpt(document: id, before: "previous line\n", selected: "hola", after: "!")
        check(try draft.deletionsBeforeInsert(current: highlighted, pasted: false) == 0,
              "Selecting the previewed text allows atomic replacement without a second AI request")
        for changed in [
            DraftExcerpt(document: UUID(), before: draft.before, selected: nil, after: draft.after),
            DraftExcerpt(document: id, before: "changed", selected: nil, after: draft.after),
            DraftExcerpt(document: id, before: draft.before, selected: "a", after: draft.after),
            DraftExcerpt(document: id, before: draft.before, selected: nil, after: "other")
        ] {
            await rejected("Reject changed field, cursor or selection", contains: "changed") {
                _ = try draft.deletionsBeforeInsert(current: changed, pasted: true)
            }
        }
        try await checkEdits()
    }

    @MainActor
    static func checkEdits() async throws {
        for scalarDeletes in [false, true] {
            let suffix = "déjà 👨‍👨‍👦 ✌🏽 🇱🇧"
            var field = "prefix " + suffix
            let id = UUID()
            func read() -> DraftExcerpt? {
                DraftExcerpt(document: id, before: field, selected: nil, after: " untouched")
            }
            try await TextEdit.erase(suffix, from: read()!, read: read, backspace: {
                if scalarDeletes { field.unicodeScalars.removeLast() } else { field.removeLast() }
            }, restore: { field += $0 })
            check(field == "prefix ", "Emoji deletion preserves surrounding text")
            field += "traducido 😘"
            try await TextEdit.erase("traducido 😘", from: read()!, read: read,
                                     backspace: { field.removeLast() }, restore: { field += $0 })
            field += suffix
            check(field == "prefix " + suffix, "Undo restores exact Unicode draft")
        }
    }

    // MARK: Saved chats

    static func checkSavedChats() throws {
        var saved = SavedChat(name: "Alex")
        saved.add(.them, " ¿Te apetece algo? ", language: .es)
        saved.add(.them, "¿Te apetece algo?", language: .es)
        check(saved.thread.turns.count == 1 && saved.thread.turns[0].text == "¿Te apetece algo?",
              "A repeated copy adds the same turn once")
        saved.add(.me, "claro, ¿dónde?", language: .es)
        check(ChatThread.transcript(saved.thread.turns) == "Them: ¿Te apetece algo?\nMe: claro, ¿dónde?",
              "Transcript identifies both speakers")
        let long = String(repeating: "a", count: 5_000) + " actually I can’t"
        saved.add(.me, long, language: .en)
        check(saved.thread.turns.last?.text == long, "A long saved message keeps the correction at its end")
        for index in 0...100 { saved.add(.them, "m\(index)", language: nil) }
        check(saved.thread.turns.count == 100 && saved.thread.turns.first?.text == "m1"
              && saved.thread.turns.last?.text == "m100", "Saved context retains the 100 latest turns in order")
        check(try JSONDecoder().decode(SavedChat.self, from: JSONEncoder().encode(saved)) == saved,
              "Saved chat identity and history survive a storage round trip")
    }

    static func checkCaptureContinuation() {
        let asked = "¿Tomamos un café mañana?"
        let answered = "Sí, puedo después del trabajo."
        var archive = SavedChat(name: "Alex")
        archive.add(.them, "¿Sigues en Barcelona?", language: .es)
        archive.add(.them, asked, language: .es)
        archive.add(.me, answered, language: .es)

        let viewport = screen("Alex", [(.them, asked), (.me, answered), (.them, "ok"), (.them, "ok")])
        let extended = CaptureContinuation.build(archive: archive.thread, capture: viewport)
        check(extended.outcome == .extended(added: 2), "A screenshot extends the archive after two distinct speaker-aware anchors")
        check(extended.thread.turns.suffix(2).map(\.text) == ["ok", "ok"],
              "Identical new bubbles remain separate messages")
        check(archive.thread.turns.count == 3, "Building the continuation leaves the saved archive untouched")
        let repeated = CaptureContinuation.build(archive: extended.thread, capture: viewport)
        check(repeated.outcome == .alreadyIncluded && repeated.thread == extended.thread,
              "Reviewing the same screenshot again adds zero turns")

        let scrolledBack = screen("Alex", [(.them, "¿Sigues en Barcelona?"), (.them, asked)])
        let earlier = CaptureContinuation.build(archive: extended.thread, capture: scrolledBack)
        check(earlier.outcome == .alreadyIncluded && earlier.thread.turns.map(\.text) == ["¿Sigues en Barcelona?", asked],
              "An older viewport uses history only up to the visible exchange")

        let spacing = screen("  ALEX  ", [(.them, "¿Tomamos un\n café mañana?"), (.me, answered), (.them, "Sí, a las seis.")])
        check(CaptureContinuation.build(archive: archive.thread, capture: spacing).outcome == .extended(added: 1),
              "OCR line breaks and extra spacing do not prevent a reliable overlap")
        check(CaptureContinuation.suggestedChat(for: spacing, among: [archive]) == archive.id,
              "A matching screenshot title and unique overlap can suggest a saved chat")

        let untitled = screen(nil, [(.them, asked), (.me, answered)])
        check(CaptureContinuation.suggestedChat(for: untitled, among: [archive]) == nil,
              "Overlap without a matching name does not suggest a saved chat")
        check(untitled.conversationToKeep() == nil && untitled.conversationToKeep(named: "Sam")?.name == "Sam",
              "An untitled screen needs an explicit name before it can be kept")
        check(screen("Alex", [(.me, asked)]).conversationToKeep() == nil,
              "A screenshot with no incoming message cannot be kept as reply context")
        var reviewed = viewport
        reviewed.lines[1].speaker = .unknown
        let kept = reviewed.conversationToKeep()
        check(kept?.id == viewport.id && kept?.id == reviewed.conversationToKeep(named: "Another name")?.id
              && kept?.thread.turns.map(\.text) == [asked, "ok", "ok"],
              "Both Keep paths share one ID and save the final included lines only")

        let wrongSpeaker = screen("Alex", [(.me, asked), (.me, answered), (.them, "Puedes traer un abrigo.")])
        let unverified = CaptureContinuation.build(archive: archive.thread, capture: wrongSpeaker)
        check(unverified.outcome == .noReliableOverlap && unverified.thread.turns.last?.text == "Puedes traer un abrigo.",
              "Wrong speakers block stitching while the current screen remains available to a request")
        check(CaptureContinuation.suggestedChat(for: wrongSpeaker, among: [archive]) == nil,
              "A matching name alone cannot suggest an archive")

        let unknown = screen("Alex", [(.unknown, "Texto sin autor"), (.them, asked), (.me, answered)])
        let unresolved = CaptureContinuation.build(archive: archive.thread, capture: unknown)
        check(unresolved.outcome == .noReliableOverlap && !unresolved.thread.turns.contains(where: {
            $0.text == "Texto sin autor"
        }), "An unreviewed speaker prevents stitching and stays out of reply context")
        let conflictingTitle = screen("Taylor", [(.them, asked), (.me, answered), (.them, "Vale.")])
        check(CaptureContinuation.suggestedChat(for: conflictingTitle, among: [archive]) == nil,
              "Conflicting titles block a suggestion even with shared visible text")
        let duplicate = SavedChat(name: "Alex", thread: archive.thread)
        check(CaptureContinuation.suggestedChat(for: viewport, among: [archive, duplicate]) == nil,
              "Two matching same-name archives require a deliberate selection")
        var sameNameOnly = SavedChat(name: "Alex")
        sameNameOnly.add(.them, "¿Te apetece salir esta noche?", language: .es)
        sameNameOnly.add(.me, "Esta noche estoy fuera de la ciudad.", language: .es)
        check(CaptureContinuation.suggestedChat(for: viewport, among: [sameNameOnly, archive]) == archive.id,
              "Distinct overlap separates two saved chats with the same name")

        var short = SavedChat(name: "Alex")
        short.add(.them, "Hola", language: .es)
        short.add(.me, "Hola", language: .es)
        let shortOnly = screen("Alex", [(.them, "Hola"), (.me, "Hola"), (.them, "¿Todo bien?")])
        check(CaptureContinuation.build(archive: short.thread, capture: shortOnly).outcome == .noReliableOverlap,
              "Short greetings do not establish reliable overlap")

        var repeatedBlock = SavedChat(name: "Alex")
        repeatedBlock.add(.them, asked, language: .es)
        repeatedBlock.add(.me, answered, language: .es)
        repeatedBlock.add(.them, "Un momento", language: .es)
        repeatedBlock.add(.them, asked, language: .es)
        repeatedBlock.add(.me, answered, language: .es)
        let ambiguous = screen("Alex", [(.them, asked), (.me, answered)])
        check(CaptureContinuation.build(archive: repeatedBlock.thread, capture: ambiguous).outcome == .noReliableOverlap,
              "A repeated viewport at two archive positions cannot establish chronology")
    }

    private static func screen(_ title: String?, _ lines: [(ChatCapture.Speaker, String)]) -> ChatCapture {
        ChatCapture(title: title, lines: lines.map { ChatCapture.Line(speaker: $0.0, text: $0.1) })
    }

    // MARK: AI requests

    static func checkTranslation(_ api: AIClient) async throws {
        let direction = Direction(from: .en, to: .es)
        let examples = ["fun now, wbu?", "having fun at the party?", "home now, you?", "nothing serious, hbu?"]
        let translations = examples.map { api.translationPrompt(direction, text: $0) }
        let replies = examples.map { text in
            let context = AIClient.ReplyContext(ChatThread(), language: .en, latest: text, screenTurns: nil)
            return api.coachingPrompt(context, language: .en)
        }
        for prompts in [translations, replies] {
            check(Set(prompts).count == 1 && prompts.allSatisfy {
                $0.contains(AIClient.chatMeaningRule) && !$0.contains("fun now") && !$0.contains("busco algo")
            }, "Different chat fragments use the same interpretation rule without a canned answer")
        }
        let spanish = Direction(from: .es, to: .es)
        StubHTTP.respond = { req in
            let prompts = try messages(req)
            check(prompts[0]["content"]!.contains("Do not add opening"), "Polish stays informal")
            return (200, Data(#"data: {"choices":[{"delta":{"content":"¿qué tal?"},"finish_reason":"stop"}]}"#.utf8))
        }
        let typed = try await api.translate("¿qué tal?", direction: spanish, polish: true) { _ in }
        let added = try await api.translate("qué tal?", direction: spanish, polish: true) { _ in }
        check(typed == "¿qué tal?" && added == "qué tal?", "Preserve authored marks and remove generated openings")
        check(AIClient.preservePolishStyle("Te llamo mañana.", draft: "te llamo manana") == "te llamo mañana",
              "Polish restores accents while retaining personal casing and the user's missing period")
        check(AIClient.preservePolishStyle("Llamo a María.", draft: "Llamo a Maria.") == "Llamo a María.",
              "Polish preserves authored periods and proper names")
        check(AIClient.preservePolishStyle("USA", draft: "usa") == "USA", "Never recase acronyms one letter at a time")
        let inbound = "¿Te apetece tomar algo?"
        StubHTTP.respond = { req in
            let json = try Self.body(of: req)
            let messages = try Self.messages(req)
            check(req.httpMethod == "POST" && req.url?.host == "api.openai.com", "Provider and method")
            check(req.value(forHTTPHeaderField: "Authorization") == "Bearer fixture", "User key in authorization header")
            check(json["store"] as? Bool == false && json["stream"] as? Bool == true, "Streaming requested, storage disabled")
            check(json["model"] as? String == "test-model", "Model from settings")
            check(messages.count == 2 && messages[1]["content"] == inbound, "Only requested message translated")
            let system = messages[0]["content"]!
            check(system.contains("Identify the source language from the message and translate to English.")
                  && system.contains("Keep text already in the target language unchanged."),
                  "Use the chosen target and detect the source from the message")
            check(system.contains("match the other person's regional variety"), "Spanish variety instruction")
            check(system.contains("exact meaning") && !system.contains("dating app"), "Faithful translation without assuming a relationship")
            check(!system.contains("Recent messages") && !system.contains("Them: "), "Translation prompt carries no chat history")
            check(!system.contains("buscas ya?") && !system.contains("my own message"), "His message is not rewritten in my voice")
            return (200, stream)
        }
        var updates: [String] = []
        let translated = try await api.translate(inbound, direction: Direction(from: .es, to: .en)) {
            updates.append($0)
        }
        check(updates == ["Fancy ", "Fancy a drink?"], "Publish translation progressively")
        check(translated == "Fancy a drink?", "Complete stream")
        updates.removeAll()
        let invisible = #"data: {"choices":[{"delta":{"content":"\u2067\u0301\u200d"},"finish_reason":"stop"}]}"# + "\n\n"
        StubHTTP.respond = { _ in (200, Data(invisible.utf8)) }
        await rejected("Reject invisible stream", contains: "incomplete") {
            _ = try await api.translate(inbound, direction: Direction(from: .es, to: .en)) { updates.append($0) }
        }
        check(updates.isEmpty, "Do not preview an invisible translation")
        let prefix = #"data: {"choices":[{"delta":{"content":"\u200f"}}]}"# + "\n\n"
        let multilingualChunk = #"data: {"choices":[{"delta":{"content":"أهلا\u0085cafe\u0301\u2028👨‍👧‍👦\u2029ma3 mum"},"finish_reason":"stop"}]}"# + "\n\n"
        StubHTTP.respond = { _ in (200, Data((prefix + multilingualChunk).utf8)) }
        let mixed = try await api.translate(inbound, direction: Direction(from: .es, to: .en)) { updates.append($0) }
        let expected = "\u{200F}أهلا\u{0085}cafe\u{0301}\u{2028}👨‍👧‍👦\u{2029}ma3 mum"
        check(updates == [expected] && mixed.utf8.elementsEqual(expected.utf8),
              "Preserve direction, combining accents, separators and emoji without a blank preview")
        StubHTTP.respond = { req in
            let prompts = try messages(req)
            let system = prompts[0]["content"]!
            check(system.contains("my own message") && system.contains(AIClient.textingRule) && system.contains("- buscas ya?"),
                  "My outgoing message is written in my voice, with my real examples")
            check(prompts[1]["content"] == "are you free now?" && !system.contains("Recent messages"),
                  "Outgoing translation sends only the draft plus preferences")
            let chunks = """
            data: {"choices":[{"delta":{"content":"¡"}}]}
            data: {"choices":[{"delta":{"content":"sí! "}}]}
            data: {"choices":[{"delta":{"content":"¿"}}]}
            data: {"choices":[{"delta":{"content":"estás libre? 🙂"},"finish_reason":"stop"}]}

            """
            return (200, Data(chunks.utf8))
        }
        updates.removeAll()
        let casual = try await api.translate("are you free now?", direction: Direction(from: .en, to: .es)) { updates.append($0) }
        check(casual == "sí! estás libre? 🙂" && updates == ["sí! ", casual],
              "Opening marks never flash in the preview, even across chunks")
        StubHTTP.respond = { _ in (200, Data("data: {\"choices\":[{\"delta\":{\"content\":\"partial\"}}]}\n\n".utf8)) }
        await rejected("Reject truncated stream", contains: "incomplete") {
            _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
        }
        StubHTTP.respond = { _ in (200, Data("data: {\"choices\":[{\"delta\":{\"refusal\":\"no\"}}]}\n\n".utf8)) }
        await rejected("Report a refusal", contains: "declined") {
            _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
        }
    }

    @MainActor
    static func checkConversationHelp(session: URLSession) async throws {
        var settings = Preferences(preferredLanguages: ["en-US", "es-ES"])
        settings.apiKey = "fixture"
        let api = AIClient(settings: settings, session: session, voice: nil)
        StubHTTP.respond = { req in
            let payload = try body(of: req)
            check(payload["model"] as? String == "gpt-6-luna" && payload["reasoning_effort"] as? String == "none",
                  "Default translation streams without reasoning")
            return (200, stream)
        }
        _ = try await api.translate("hola", direction: Direction(from: .es, to: .en)) { _ in }
        let lock = NSLock()
        var transcripts: [String] = []
        StubHTTP.respond = { req in
            let payload = try body(of: req)
            let prompts = try messages(req)
            let system = prompts[0]["content"]!
            let text = prompts[1]["content"]!
            let deep = lock.withLock {
                transcripts.append(text)
                return transcripts.count > 1
            }
            check(payload["model"] as? String == (deep ? "gpt-6.1-terra" : "gpt-6-luna")
                  && payload["reasoning_effort"] as? String == "low" && payload["n"] == nil,
                  "Each request reasons once on the selected model")
            check(system.contains(AIClient.guidanceRule) == deep && system.contains(AIClient.choiceRule),
                  "Only explicit guidance asks for evidence and uncertainty")
            check(text.contains("Me: i work till 5") && text.contains("Them: coffee at 3?"),
                  "An earlier constraint survives more than 24 messages")
            return (200, try envelope(coachPayload))
        }
        let chat = Conversation { AIClient(settings: $0, session: session, voice: nil) }
        var context = ChatThread()
        context.add(.me, "i work till 5", language: .en)
        for i in 0..<28 { context.add(.them, "message \(i)", language: .en) }
        chat.reply(to: "coffee at 3?", using: context, with: settings)
        while chat.thinking { try await Task.sleep(for: .milliseconds(5)) }
        check(lock.withLock { transcripts.count == 1 }, "No speculative guidance call")
        chat.requestGuidance()
        chat.requestGuidance()
        while chat.thinking { try await Task.sleep(for: .milliseconds(5)) }
        check(lock.withLock { transcripts.count == 2 && transcripts.first == transcripts.last },
              "Guidance reuses exactly the approved conversation once")
        StubHTTP.respond = { _ in (503, Data()) }
        chat.requestGuidance()
        while chat.thinking { try await Task.sleep(for: .milliseconds(5)) }
        check(chat.coachError != nil && chat.coaching?.replies.count == 3, "Guidance failure preserves useful drafts")
        StubHTTP.respond = { req in
            let text = try messages(req)[1]["content"]!
            check(text.contains("interested but not tonight") && text.contains("Me: i work till 5"),
                  "An explicit direction reuses the approved context")
            return (200, try envelope(coachPayload))
        }
        chat.refine("interested but not tonight")
        while chat.thinking { try await Task.sleep(for: .milliseconds(5)) }
        check(chat.replyIntent != nil && chat.coaching?.replies.count == 3, "Direction revises the current choices")
        chat.reset()
        check(chat.replyIntent == nil, "A new exchange cannot inherit a private direction")
        chat.requestGuidance()
        check(!chat.thinking && chat.coaching == nil, "Closing a conversation discards its guidance context")
        StubHTTP.respond = { req in
            let system = try messages(req)[0]["content"]!
            check(system.contains(AIClient.mixedRule) && !system.contains("Set meaning to an empty"),
                  "A mixed message preserves Latin script and gets an explanation")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: ChatThread(), language: .en, latest: "ma ra7 2e2dar abel l 8")
        StubHTTP.respond = { req in
            let system = try messages(req)[0]["content"]!
            check(system.contains("no further contact"), "Explicit boundaries can end the conversation")
            return (200, try envelope(["read": "They asked you to stop.", "next_move": "Leave it here.", "replies": []]))
        }
        check(["please stop messaging me", "Do not contact me again!", "Deja de escribirme.", "No me escribas más, por favor."]
              .allSatisfy(LanguageDetector.explicitStop), "Recognize explicit no-contact requests in English and Spanish")
        check(!["don't stop texting me", "no dejes de escribirme", "leave me alone?", "he said stop messaging me",
                "stop texting me until 5", "“please stop messaging me”"].contains(where: LanguageDetector.explicitStop),
              "Negations, quotes and temporary boundaries still need interpretation")
        check(["I want this to end. I don’t want any more texts from you.",
               "Quiero cerrar esto. Te pido que no vuelvas a escribirme.",
               "I do not want any more messages from you", "I want to end this!\nPlease don’t contact me anymore.",
               "No quiero que me escribas más", "Te pido que no me contactes más.",
               "No quiero recibir más mensajes tuyos."].allSatisfy(LanguageDetector.explicitStop),
              "A direct request can follow an explicit closing sentence")
        check(!["They said: I don’t want any more texts from you.", "If I say stop texting me, will you?",
                "I want this to end. Don't stop texting me.", "He wrote\nStop messaging me",
                "I don’t want any more texts from you tonight", "No quiero que me escribas más tarde.",
                "Quiero cerrar esto. ¿Te pido que no vuelvas a escribirme?", "Me dijo que no me contactes más."]
                .contains(where: LanguageDetector.explicitStop), "Keep attributed, negated and time-limited speech in context")
        let indirect = try await api.coaching(for: ChatThread(), language: .en, latest: "I would prefer we end this here.")
        check(indirect.replies.isEmpty, "A model can also recognize an indirect request to stop")
        StubHTTP.respond = { _ in fatalError("A direct request to stop must stay local") }
        let stop = try await api.coaching(for: ChatThread(), language: .en, latest: "please stop messaging me")
        check(stop.replies.isEmpty && !stop.nextMove.isEmpty, "A no-contact response has no insertable replies")
    }

    static func checkCoaching(_ api: AIClient) async throws {
        var thread = ChatThread()
        thread.add(.them, "¿Te apetece tomar algo?", language: .es)
        StubHTTP.respond = { req in
            let json = try Self.body(of: req)
            let messages = try Self.messages(req)
            let format = json["response_format"] as! [String: Any]
            let schema = format["json_schema"] as! [String: Any]
            check(schema["strict"] as? Bool == true && json["stream"] == nil, "Structured reply ideas requested")
            let system = messages[0]["content"]!
            check(system.contains(ChatMode.conversation.goal) && system.contains(AIClient.choiceRule),
                  "Mode goal and noncommittal choices sent")
            check(system.contains("32, Eixample, can host") && system.contains("never invent"), "Only my facts are used")
            check(system.contains("They write in Spanish"), "Replies in their language")
            check(!system.contains("dating app") && system.contains(AIClient.writingRule), "General chat with standalone alternatives")
            check(system.contains("- buscas ya?") && system.contains("never like an assistant"), "Replies copy my real texts")
            check(messages[1]["content"]!.contains("Them: ¿Te apetece tomar algo?"), "Chat memory sent for context")
            return (200, try envelope(coachPayload))
        }
        let coaching = try await api.coaching(for: thread, language: .es)
        check(coaching.replies.count == 3 && coaching.replies[0].reply == "Dónde?" && coaching.nextMove == "Suggest a time tonight."
              && coaching.replies[2].style == "Move to meeting", "Decode read, next move and three styled replies")
        StubHTTP.respond = { _ in preconditionFailure("An empty chat must not make a request") }
        await rejected("Empty chats need context", contains: "Copy a message") {
            _ = try await api.coaching(for: ChatThread(), language: .en)
        }
        StubHTTP.respond = { req in
            let system = try messages(req)[0]["content"]!
            check(!system.contains("openers"), "Reply to the provided message")
            var english = coachPayload
            english["replies"] = coachRows.map { ["style": $0["style"]!, "reply": $0["meaning"]!, "meaning": ""] }
            return (200, try envelope(english))
        }
        _ = try await api.coaching(for: ChatThread(), language: .en, latest: "How is your day?")
        check(true, "Replies in my own language need no translation")
        StubHTTP.respond = { _ in
            var short = coachPayload
            short["replies"] = Array(coachRows.prefix(2))
            return (200, try envelope(short))
        }
        await rejected("Reject missing replies", contains: "suggestions") { _ = try await api.coaching(for: thread, language: .es) }
        StubHTTP.respond = { _ in
            var untranslated = coachPayload
            untranslated["replies"] = coachRows.map { ["style": $0["style"]!, "reply": $0["reply"]!, "meaning": ""] }
            return (200, try envelope(untranslated))
        }
        await rejected("Reject replies without a translation", contains: "suggestions") {
            _ = try await api.coaching(for: thread, language: .es)
        }
        StubHTTP.respond = { _ in
            var untranslated = coachPayload
            var rows = coachRows
            rows[1]["meaning"] = "\u{200D}"
            untranslated["replies"] = rows
            return (200, try envelope(untranslated))
        }
        await rejected("Reject an invisible required meaning", contains: "suggestions") {
            _ = try await api.coaching(for: thread, language: .es)
        }
    }

    static func checkThinkFirst(session: URLSession, prefs: Preferences) async throws {
        var settings = prefs
        let writerModel = "ft:voice-fixture"
        let plannerModel = "gpt-5.4-2026-03-05"
        settings.thinkFirst = nil
        settings.model = writerModel
        settings.plannerModel = plannerModel
        settings.myTexts = "voice sample sentinel"
        let bank = VoiceBank(file: .init(version: 1, relations: ["friend"], cards: [:],
                                         examples: [.init(a: "Grindr", r: 0, p: 0, c: ["Them: hola"], m: "bank sample sentinel")]))
        let api = AIClient(settings: settings, session: session, voice: bank, readPreferences: { settings })
        var history = ChatThread()
        history.add(.me, "Old text outside the writer's window", language: .en)
        for index in 0..<32 { history.add(.them, "Earlier detail \(index)", language: .es) }
        history.add(.me, "El viernes a las nueve me va bien.", language: .es)
        history.add(.them, "Sí, pero dime dónde.", language: .es)

        let lock = NSLock()
        var calls: [String] = []
        StubHTTP.respond = { req in
            let model = try body(of: req)["model"] as? String ?? "missing"
            let user = try messages(req)[1]["content"] ?? ""
            check(user.contains("Old text outside the writer's window"), "A single request preserves the planner history budget")
            lock.withLock { calls.append(model) }
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: history, language: .es, thinkFirst: false)
        check(lock.withLock { calls == [writerModel] }, "Quick replies use a single request even with a voice bank")
        lock.withLock { calls.removeAll() }

        let plan: [String: Any] = [
            "read": "They're asking where to meet.", "next_move": "Suggest a place or ask for one.",
            "facts": ["Friday at 9 is agreed."], "unknowns": ["Meeting place"], "boundaries": ["Do not assume who will host."],
            "approaches": ["Ask for location", "Acknowledge the time", "Offer to choose a place together"]
        ]
        StubHTTP.respond = { req in
            let payload = try body(of: req)
            let model = payload["model"] as? String ?? "missing"
            let prompts = try messages(req)
            let system = prompts[0]["content"] ?? ""
            let user = prompts[1]["content"] ?? ""
            lock.withLock { calls.append(model) }
            if model == plannerModel {
                check(payload["reasoning_effort"] as? String == "medium" && payload["store"] as? Bool == false,
                      "The configured planner receives its own effort and storage options")
                check(user.contains("Old text outside the writer's window") && user.contains("Sí, pero dime dónde."),
                      "The planner reasons over the selected reply context")
                check(!system.contains("openers") && !system.contains("toward meeting"), "Planning follows this conversation")
                check(!system.contains("voice sample sentinel") && !system.contains("bank sample sentinel"),
                      "The planner does not receive writing examples")
                return (200, try envelope(plan))
            }
            check(model == writerModel && payload["store"] as? Bool == false && payload["reasoning_effort"] == nil,
                  "The configured voice model writes without a forced reasoning setting")
            check(system.contains(AIClient.writingRule), "The writer generates independent, single-message alternatives")
            check(system.contains("voice sample sentinel") && system.contains("bank sample sentinel"),
                  "The writing model keeps available voice examples")
            check(user.contains("Friday at 9 is agreed.") && user.contains("Meeting place") &&
                  user.contains("Do not assume who will host.") && user.contains("Sí, pero dime dónde.") &&
                  !user.contains("Old text outside the writer's window"),
                  "The writer receives facts, uncertainty, boundaries and the latest exchange")
            return (200, try envelope(coachPayload))
        }
        let result = try await api.coaching(for: history, language: .es)
        check(lock.withLock { calls == [plannerModel, writerModel] }, "By default, the planner runs before the tuned writing model")
        check(result.read == "They're asking where to meet." && result.nextMove == "Suggest a place or ask for one." &&
              result.replies.map(\.style) == prefs.mode.threeStyles && result.replies[0].reply == "Dónde?",
              "The result uses the planner's read and the writer's drafts with the configured approach labels")

        var defaultOn = settings
        defaultOn.thinkFirst = true
        let overridden = AIClient(settings: defaultOn, session: session, voice: nil, readPreferences: { defaultOn })
        lock.withLock { calls.removeAll() }
        StubHTTP.respond = { req in
            let model = try body(of: req)["model"] as? String ?? "missing"
            lock.withLock { calls.append(model) }
            return (200, try envelope(coachPayload))
        }
        _ = try await overridden.coaching(for: history, language: .es, thinkFirst: false)
        check(lock.withLock { calls == [writerModel] }, "The per-reply control can turn off the saved Think first default")

        lock.withLock { calls.removeAll() }
        StubHTTP.respond = { req in
            let model = try body(of: req)["model"] as? String ?? "missing"
            lock.withLock { calls.append(model) }
            var incomplete = plan
            incomplete["approaches"] = ["Ask for location"]
            return (200, try envelope(incomplete))
        }
        await rejected("Reject an incomplete plan", contains: "reply plan") {
            _ = try await api.coaching(for: history, language: .es, thinkFirst: true)
        }
        check(lock.withLock { calls == [plannerModel] }, "An invalid plan does not cause a writing request")

        lock.withLock { calls.removeAll() }
        var pending: (() -> Void)?
        StubHTTP.respond = { req in
            let model = try body(of: req)["model"] as? String ?? "missing"
            lock.withLock { calls.append(model) }
            return (201, try envelope(plan))
        }
        StubHTTP.delayDelivery = { status, deliver in
            guard status == 201 else { return false }
            let loop = CFRunLoopGetCurrent()
            lock.withLock {
                pending = {
                    CFRunLoopPerformBlock(loop, "kCFRunLoopDefaultMode" as CFString, deliver)
                    CFRunLoopWakeUp(loop)
                }
            }
            return true
        }
        defer { StubHTTP.delayDelivery = nil }
        let cancelled = Task { try await api.coaching(for: history, language: .es, thinkFirst: true) }
        for _ in 0..<300 where lock.withLock({ pending == nil }) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let release = lock.withLock { pending }
        check(release != nil, "A slow planner is in flight before cancellation")
        cancelled.cancel()
        release?()
        let outcome = await cancelled.result
        if case .success = outcome { preconditionFailure("Cancelled replies must not return a result") }
        check(lock.withLock { calls == [plannerModel] }, "Cancelling the planner prevents the second request")
    }

    static func checkReplyComparison(session: URLSession, prefs: Preferences) async throws {
        var account = prefs
        account.myTexts = "personal writing example"
        account.aboutMe = "personal profile detail"
        account.mode.goal = "personal goal"
        account.plannerModel = "gpt-5.4-2026-03-05"
        let scenario = ReplyComparison.scenarios[1]
        let plan: [String: Any] = [
            "read": "Saturday after nine.", "next_move": "Ask for a place.",
            "facts": ["Saturday after nine"], "unknowns": ["Meeting place"], "boundaries": [],
            "approaches": ["Ask where", "Confirm", "Offer ideas"]
        ]
        let lock = NSLock()
        var requests: [String] = []
        StubHTTP.respond = { req in
            let payload = try body(of: req)
            let model = payload["model"] as? String ?? "missing"
            let prompt = try messages(req).compactMap { $0["content"] }.joined(separator: "\n")
            check(!prompt.contains("personal writing example") && !prompt.contains("personal profile detail") &&
                  !prompt.contains("personal goal") && prompt.contains("por dónde quedamos?"),
                  "Comparison uses the fictional chat without sending personal prompt content")
            lock.withLock { requests.append(model) }
            return (200, try envelope(model == "gpt-5.4-2026-03-05" ? plan : coachPayload))
        }
        let result = try await ReplyComparison.run(scenario, with: account, first: .thinkFirst) {
            AIClient(settings: $0, session: session, voice: nil)
        }
        check(result.a.mode == .thinkFirst && result.b.mode == .quick && result.a.seconds >= 0 && result.b.seconds >= 0,
              "Comparison records both results and their timing in the selected blind order")
        check(lock.withLock { requests == ["gpt-5.4-2026-03-05", prefs.modelName, prefs.modelName] },
              "Comparison uses exactly three requests with the configured models")
    }

    static func checkScreenTrust() async throws {
        typealias Row = ChatScreenshotOCR.TextRow
        let date = Date()
        func row(_ message: String, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 0.33, score: Float = 0.98) -> Row {
            Row(text: message, bounds: CGRect(x: x, y: y, width: width, height: 0.025), confidence: score)
        }
        let title = row("Sam", 0.4, 0.08, width: 0.2)
        let mine = row("I work until five", 0.56, 0.28)
        let theirs = row("Coffee at six?", 0.09, 0.44)
        let composer = row("Type a message", 0.15, 0.90)
        let clear = [title, mine, theirs, composer]
        func read(_ rows: [Row], shared: Bool = true, aspect: Double = 2.1) throws -> ChatCapture {
            try ChatScreenshotOCR.reconstruct(rows, aspect: aspect, capturedAt: date, shared: shared)
        }
        let good = try read(clear)
        check(good.canSuggestAutomatically && good.title == "Sam" && good.lines.map(\.speaker) == [.me, .them],
              "A clear full-screen share can qualify for automatic screenshot suggestions")
        check(!good.requiringReview().canSuggestAutomatically,
              "Opening an edit field cannot automatically use the original screen")
        check(try !read(clear + [row("مرحبا", 0.10, 0.67)]).canSuggestAutomatically,
              "Unverified right-to-left layouts require speaker review")
        check(try !read(clear, shared: false).canSuggestAutomatically,
              "Shortcut and paste require review even for a clear chat")
        check(try !read(clear, aspect: 1.3).canSuggestAutomatically,
              "Crops require confirmation of their speakers")
        check(try !read([title, theirs, composer]).canSuggestAutomatically, "One-sided chats require review")
        check(try !read([mine, theirs, composer]).canSuggestAutomatically, "An unidentified screen requires review")
        check(try !read([title, mine, theirs]).canSuggestAutomatically, "A missing composer requires review")
        let correction = try read(clear + [row("7:15", 0.08, 0.66, width: 0.12)])
        check(correction.lines.last?.text == "7:15" && correction.lines.last?.speaker == .them &&
              !correction.canSuggestAutomatically, "Preserve a standalone time answer for review")
        var stamp = row("7:15", 0.74, 0.37, width: 0.1)
        stamp.bounds.size.height = 0.009
        let decorated = try read(clear + [stamp, row("7:15 PM", 0.43, 0.54, width: 0.14)])
        check(decorated.lines.map(\.text) == good.lines.map(\.text),
              "Tiny timestamps and centered time separators stay out of conversations")
        let correctionAfterLabel = try read(clear + [row("Type a message", 0.09, 0.60), row("make it eight", 0.11, 0.70)])
        check(correctionAfterLabel.lines.suffix(2).map(\.text) == ["Type a message", "make it eight"] &&
              !correctionAfterLabel.canSuggestAutomatically, "A phrase matching a composer cannot hide later corrections")
        let falseComposer = try read([title, mine, theirs, row("Type a message", 0.11, 0.805),
                                      row("actually, cancel", 0.10, 0.865)])
        check(falseComposer.lines.last?.text == "actually, cancel" && !falseComposer.canSuggestAutomatically,
              "Text after a possible composer must be reviewed, never answer a stale invitation")
        let near = try read([title, mine, theirs, row("Type a message", 0.12, 0.57),
                             row("qwerty", 0.24, 0.70, width: 0.5)])
        check(near.lines.map(\.text) == good.lines.map(\.text) && !near.canSuggestAutomatically,
              "A composer above the keyboard stays out of the transcript")
        for (index, keys) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
            let y = 0.70 + CGFloat(index) * 0.06
            let typing = try read([title, mine, theirs, row("unsent private draft", 0.1, 0.575),
                                   row("hey", 0.42, 0.645), row(keys, 0.1, y, width: 0.7)])
            check(typing.lines.map(\.text) == good.lines.map(\.text) && !typing.canSuggestAutomatically,
                  "Recognizing keyboard row \(index) keeps suggestions and unsent drafts out")
        }
        let separateKeys = "zxcvbnm".enumerated().map { index, letter in
            row(String(letter), 0.18 + CGFloat(index) * 0.10, 0.82, width: 0.04)
        }
        let split = try read([title, mine, theirs, row("unsent private draft", 0.1, 0.575)] + separateKeys)
        check(split.lines.map(\.text) == good.lines.map(\.text) && !split.canSuggestAutomatically,
              "Separate third-row letters are enough to exclude a draft")
        let keyboardChat = try read(clear + [row("I prefer QWERTY keyboards", 0.09, 0.60, width: 0.55),
                                              row("Actually cancel", 0.09, 0.70)])
        check(keyboardChat.lines.suffix(2).map(\.text) == ["I prefer QWERTY keyboards", "Actually cancel"],
              "Talking about a keyboard cannot hide the next message")
        let numbers = try read([title, mine, theirs, row("unsent private draft", 0.1, 0.575),
                                row("123", 0.04, 0.88, width: 0.08), row("return", 0.78, 0.88, width: 0.17)])
        check(numbers.lines.map(\.text) == good.lines.map(\.text) && !numbers.canSuggestAutomatically,
              "Bottom-row keyboard markers also exclude draft text")
        // A screenshot's language can differ from both the app and the user's primary language.
        for (placeholder, status, day, delivered, space, enter) in [
            ("Type a message…", "Typing…", "Yesterday", "Read", "space", "return"),
            ("Escribí un mensaje…", "En línea", "Ayer", "Leído", "espacio", "intro"),
            ("Écrire un message…", "En train d’écrire…", "Aujourd'hui", "Distribué", "espace", "retour"),
            ("Scrivi un messaggio…", "Sta scrivendo…", "Ieri", "Consegnato", "spazio", "invio"),
            ("Nachricht schreiben…", "Schreibt…", "Gestern", "Zugestellt", "Leerzeichen", "Eingabe"),
            ("Escreve uma mensagem…", "A escrever…", "Ontem", "Entregue", "espaço", "retorno"),
            ("Digite uma mensagem…", "Digitando…", "Hoje", "Visualizado", "espaço", "enter")
        ] {
            var receipt = stamp
            receipt.text = delivered
            let screen = try read([title, row(status, 0.4, 0.115, width: 0.2), mine, receipt, theirs,
                                   row(day, 0.4, 0.19, width: 0.2), row(placeholder, 0.15, 0.9)])
            check(screen.title == "Sam" && screen.lines.map(\.text) == good.lines.map(\.text)
                  && screen.canSuggestAutomatically, "Localized chat controls: \(placeholder)")
            let withKeys = try read([title, mine, theirs, row("unsent", 0.1, 0.575),
                                     row(space, 0.35, 0.88, width: 0.25), row(enter, 0.78, 0.88, width: 0.17)])
            check(withKeys.lines.map(\.text) == good.lines.map(\.text) && !withKeys.canSuggestAutomatically,
                  "Localized bottom row excludes unsent content: \(space)")
            let ambiguous = try read(clear + [row(day, 0.09, 0.55), row(delivered, 0.09, 0.61),
                                              row(placeholder, 0.09, 0.70), row("No", 0.09, 0.77)])
            check(ambiguous.lines.suffix(4).map(\.text) == [day, delivered, placeholder, "No"]
                  && !ambiguous.canSuggestAutomatically, "Labels inside a chat cannot hide later messages")
        }
        for keys in ["QWERTZUIOPÜ", "QWERTZUIOP", "AZERTYUIOP"] {
            let localized = try read([title, mine, theirs, row("unsent", 0.1, 0.575),
                                      row(keys, 0.1, 0.70, width: 0.7)])
            check(localized.lines.map(\.text) == good.lines.map(\.text), "Exclude drafts above \(keys)")
        }
        let edge = try read([title, mine, theirs, row("Nachricht", 0.07, 0.89)])
        check(edge.lines.last?.text == "Nachricht" && !edge.canSuggestAutomatically,
              "Keep ambiguous one-word replies near the left edge")
        let question = try read([title, mine, theirs, row("Messaggio?", 0.09, 0.89)])
        check(question.lines.last?.text == "Messaggio?" && !question.canSuggestAutomatically,
              "A question about a message is not a placeholder")
        for label in ["Posteingang", "Unbekannte Nummer", "Messaggi", "Mittente sconosciuto",
                      "4 membri", "Boîte de réception", "Número desconhecido", "Caixa de entrada"] {
            let unidentified = try read([row(label, 0.14, 0.08), mine, theirs, composer])
            check(unidentified.title == nil && !unidentified.canSuggestAutomatically, "Unsafe header: \(label)")
        }
        let withStatus = try read(clear + [row("En línea", 0.40, 0.115, width: 0.20)])
        check(withStatus.title == "Sam" && withStatus.canSuggestAutomatically, "A presence label is not a second contact")
        let group = try read(clear + [row("3 participantes", 0.34, 0.115)])
        check(group.title == nil && !group.canSuggestAutomatically, "A group count precludes identifying one sender")
        let unknownHeader = try read([row("Unknown sender", 0.35, 0.08), mine, theirs, composer])
        check(unknownHeader.title == nil && !unknownHeader.canSuggestAutomatically, "An unknown sender is not a name")
        for label in ["Messages", "WhatsApp", "Grindr", "Instagram", "Signal", "Telegram"] {
            let screen = try read([row(label, 0.14, 0.08), mine, theirs, composer])
            check(screen.title == nil && !screen.canSuggestAutomatically, "A navigation label cannot identify a contact")
        }
        let clipped = try read(clear + [row("not before...", 0.0, 0.36)])
        check(!clipped.lines.contains { $0.text == "not before..." } && clipped.canSuggestAutomatically,
              "Fragments at image edges are left out without asking")
        let inlineName = try read(clear + [row("Alex: Wait", 0.08, 0.36)])
        check(!inlineName.lines.contains { $0.text == "Alex: Wait" } && inlineName.canSuggestAutomatically,
              "A line with an unclear sender is left out without asking")
        check(try !read(clear + [row("I'm coming", 0.57, 0.67)]).canSuggestAutomatically,
              "The last visible message must belong to them")
        check(try !read(clear + [row("maybe", 0.10, 0.67, score: 0.55)]).canSuggestAutomatically,
              "An uncertain transcription requires review")
        let weak = try read(clear + [row("private", 0.10, 0.67, score: 0.09)])
        check(!weak.canSuggestAutomatically && weak.lines.last?.speaker == .unknown,
              "Very weak OCR remains locally reviewable and starts excluded")
        check(try !read(clear + [row("later?", 0.20, 0.70)]).canSuggestAutomatically,
              "Borderline alignment cannot trigger an automatic suggestion")
        check(try !read(clear + [row("unrelated", 0.10, 0.28)]).canSuggestAutomatically,
              "Side-by-side text requires confirmation")
        check(try !read(clear + [row("qwerty", 0.22, 0.70, width: 0.5)]).canSuggestAutomatically,
              "A keyboard in the screenshot can hide the composer and needs review")
        check(try !read(clear + [row("pin 349101", 0.10, 0.47)]).canSuggestAutomatically,
              "Sensitive text anywhere on screen blocks automatic use")
        for secret in ["password: mint canoe", "token: invented", "code 12\n34", "La contraseña es canela"] {
            let unsafe = ChatCapture(title: "Sam", lines: [
                .init(speaker: .me, text: secret), .init(speaker: .them, text: "Coffee at six?")
            ], clearSharedScreen: true)
            let reviewed = try unsafe.reviewedForKeyboard()
            check(!unsafe.canSuggestAutomatically && !reviewed.canSuggestAutomatically,
                  "A reviewed screenshot cannot bypass sensitive text screening")
        }
        let encoded = try JSONEncoder().encode(good)
        let roundTrip = try JSONDecoder().decode(ChatCapture.self, from: encoded)
        check(roundTrip.canSuggestAutomatically, "Recognition eligibility survives the handoff")
        var old = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        old.removeValue(forKey: "review")
        let legacy = try JSONDecoder().decode(ChatCapture.self, from: JSONSerialization.data(withJSONObject: old))
        check(!legacy.canSuggestAutomatically, "Pre-upgrade screenshots need review")

        let orphan = try screen("Sam", [(.unknown, "private"), (.them, "yeah!")]).reviewedForKeyboard()
        check(!orphan.canSuggestAutomatically, "Reviewing an answer alone cannot restore the omitted question")
        let exchange = try screen("Sam", [(.me, "tea?"), (.them, "yeah!")]).reviewedForKeyboard()
        check(exchange.canSuggestAutomatically, "Keep a short answer with its question eligible")

        var draft = screen("Sam", [(.them, "I work untl five"), (.unknown, "private"), (.me, "Coffee at six?")])
        draft.swapSpeakers()
        check(draft.lines.map(\.speaker) == [.me, .unknown, .them], "Swap sides preserves exclusions")
        draft.lines[0].text = "  I work until five  "
        let checked = try draft.reviewedForKeyboard()
        check(checked.id == draft.id && checked.lines.map(\.id) == [draft.lines[0].id, draft.lines[2].id] &&
              checked.lines.map(\.text) == ["I work until five", "Coffee at six?"] && checked.canSuggestAutomatically,
              "Corrections retain identity, remove excluded text and allow handoff")
        check(try draft.reviewedForKeyboard(titled: "  Jamie  ").title == "Jamie",
              "A corrected name replaces the OCR guess")
        check(try draft.reviewedForKeyboard(titled: " ").title == nil,
              "The reviewer can remove the OCR name entirely")
        let automatic = try good.forShare(excluding: [], allowAutomatic: true)
        let manual = try good.forShare(excluding: [], allowAutomatic: false)
        check(automatic == good && manual == good.requiringReview(), "Share can require review for one clear screen")
        let anonymous = try good.forShare(excluding: [], allowAutomatic: true, includeTitle: false)
        check(anonymous.title == nil && !anonymous.canSuggestAutomatically && anonymous.lines == good.lines,
              "A shared chat can omit the name while preserving its messages for review")
        let withPrivate = try read(clear + [row("private appointment", 0.08, 0.38)])
        let filtered = try withPrivate.forShare(excluding: [withPrivate.lines[1].id], allowAutomatic: true)
        let serialized = String(decoding: try JSONEncoder().encode(filtered), as: UTF8.self)
        check(!serialized.contains("private appointment") && filtered.lines.map(\.text) == good.lines.map(\.text) &&
              !filtered.canSuggestAutomatically && filtered.id == withPrivate.id && filtered.capturedAt == withPrivate.capturedAt,
              "Share exclusion removes text before handoff, keeps expiry and requires review")
        await rejected("Share needs at least one line", contains: "at least one") {
            _ = try good.forShare(excluding: Set(good.lines.map(\.id)), allowAutomatic: false)
        }
        let saved = SavedChat(name: "Sam", thread: good.thread)
        check(CaptureContinuation.suggestedChat(for: filtered, among: [saved]) == nil &&
              CaptureContinuation.build(archive: saved.thread, capture: filtered).outcome == .noReliableOverlap,
              "Share exclusions cannot splice a private gap into a saved conversation")
        let again = try checked.requiringReview().reviewedForKeyboard()
        check(CaptureContinuation.suggestedChat(for: again, among: [saved]) == nil &&
              CaptureContinuation.build(archive: saved.thread, capture: again).outcome == .noReliableOverlap,
              "Omitting a private line cannot create an archive match on a second review")
        draft.lines[0].text = "Token 829481"
        check(try !draft.reviewedForKeyboard().canSuggestAutomatically,
              "Explicit correction cannot bypass sensitive text checks")
        draft.lines[0].text = "   "
        await rejected("Empty edits must be excluded", contains: "empty") { _ = try draft.reviewedForKeyboard() }
        draft.lines[0].text = String(repeating: "a", count: ChatCapture.maxLineLength + 1)
        await rejected("Edits are never silently truncated", contains: "Shorten") { _ = try draft.reviewedForKeyboard() }
    }

    static func checkScreenCapture(_ api: AIClient) async throws {
        let capturedAt = Date(timeIntervalSince1970: 100_000)
        var capture = ChatCapture(title: "  Sample contact  ", lines: [
            .init(speaker: .them, text: " ¿A qué hora? "),
            .init(speaker: .unknown, text: "Unread messages"),
            .init(speaker: .unknown, text: "a las nueve"),
            .init(speaker: .them, text: "vale"),
            .init(speaker: .them, text: "vale"),
            .init(speaker: .unknown, text: "  ")
        ], capturedAt: capturedAt)
        check(capture.title == "Sample contact" && capture.lines.count == 5,
              "Screen capture trims OCR fields and omits blank lines")
        check(capture.isFresh(now: capturedAt.addingTimeInterval(599)) &&
              !capture.isFresh(now: capturedAt.addingTimeInterval(601)) &&
              !capture.isFresh(now: capturedAt.addingTimeInterval(-1)),
              "Screen capture has a ten-minute window and rejects future timestamps")
        let cropped = try ChatScreenshotOCR.reconstruct([
            .init(text: "Are you still on the train?", bounds: CGRect(x: 0.18, y: 0.06, width: 0.42, height: 0.05), confidence: 1),
            .init(text: "Nearly there", bounds: CGRect(x: 0.59, y: 0.36, width: 0.20, height: 0.05), confidence: 1),
            .init(text: "Unread messages", bounds: CGRect(x: 0.37, y: 0.82, width: 0.24, height: 0.05), confidence: 1)
        ], aspect: 1.2, capturedAt: capturedAt)
        check(cropped.thread.turns.map(\.text) == ["Are you still on the train?", "Nearly there"] &&
              cropped.lines.map(\.speaker) == [.them, .me, .unknown],
              "A cropped conversation keeps the visible exchange and excludes an unassigned divider")
        check(cropped.replyPrompt == "You wrote last. They said “Are you still on the train?”",
              "An excluded divider cannot hide who wrote last")
        var changed = cropped
        changed.lines[1].speaker = .unknown
        check(changed.replyPrompt == "Reply to “Are you still on the train?”",
              "Excluding the last message restores the prior reply target")
        changed.swapSpeakers()
        check(changed.replyPrompt == nil, "No target is shown when only my own messages remain")
        check(try JSONDecoder().decode(ChatCapture.self, from: JSONEncoder().encode(capture)) == capture,
              "The keyboard handoff preserves capture and preview line identities")
        check(capture.thread.turns.map(\.text) == ["¿A qué hora?", "vale", "vale"],
              "Capture preserves ordered repetitions and excludes unassigned text")
        capture.lines[2].speaker = .me
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            check(input.split(separator: "\n").dropFirst().elementsEqual([
                "Them: ¿A qué hora?", "[Messages omitted]", "Me: a las nueve", "Them: vale", "Them: vale"
            ]), "A screen reply sends the confirmed turns and omits headers and excluded OCR text")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: capture.thread, language: .es)
        let long = (0...ChatCapture.maxLines).map { index in
            ChatCapture.Line(speaker: .them, text: "\(index): " + String(repeating: "a", count: 800))
        }
        let bounded = ChatCapture(title: nil, lines: long, capturedAt: capturedAt)
        check(bounded.lines.count == ChatCapture.maxLines && bounded.lines.first?.text.hasPrefix("1: ") == true &&
              bounded.lines.last?.text.count == ChatCapture.maxLineLength,
              "Capture keeps the latest bounded screen text for the keyboard")
        check(bounded.omittedEarlier == 1 && bounded.sizeNotice?.contains("600") == true &&
              bounded.thread.turns.isEmpty && bounded.replyPrompt == nil,
              "A clipped message cannot become a reply target without a speaker choice")
        var partial = ChatCapture(title: "Sam", lines: [
            .init(speaker: .me, text: "Around tonight?"),
            .init(speaker: .them, text: "I can make it"),
            .init(speaker: .them, text: String(repeating: "a", count: 605) + " unless I have to work")
        ], clearSharedScreen: true)
        let handoff = try partial.forShare(excluding: [], allowAutomatic: true)
        let decoded = try JSONDecoder().decode(ChatCapture.self, from: JSONEncoder().encode(handoff))
        check(decoded.lines.last?.shortened == true && decoded.sizeNotice != nil &&
              decoded.replyPrompt == "Reply to “I can make it”" && !decoded.canSuggestAutomatically,
              "The size warning survives Share and does not expose a partial message as a target")
        check(try !partial.reviewedForKeyboard().canSuggestAutomatically,
              "Review cannot silently turn an incomplete exchange into an automatic reply")
        partial.lines[2].speaker = .them
        let manual = try partial.reviewedForKeyboard()
        check(!manual.canSuggestAutomatically && manual.sizeNotice != nil &&
              CaptureContinuation.suggestedChat(for: manual, among: [SavedChat(name: "Sam", thread: manual.thread)]) == nil,
              "A manually included fragment cannot trigger automatic suggestions or match saved history")
    }

    static func checkContextBounds(_ api: AIClient) async throws {
        var saved = SavedChat(name: "Alex")
        for index in 0..<54 {
            saved.add(.them, "turn \(index)", language: .es)
        }
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            let turns = input.split(separator: "\n").dropFirst()
            check(turns.count == 48 && turns.first == "Them: turn 6" && turns.last == "Them: turn 53",
                  "Replies send the latest 48 turns once and in order")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: saved.thread, language: .es, latest: "turn 53")

        let shown = AIClient.ReplyContext(saved.thread, language: .es, latest: "turn 53")
        check(shown.omitted == 6 && shown.turns.count == 48 && shown.turns.last?.text == "turn 53",
              "The inspectable context matches the submitted turn limit without a duplicate paste")
        var manyEmoji = ChatThread()
        for index in 0..<18 {
            manyEmoji.add(.me, "\(index)" + String(repeating: "👍🏽", count: 1000), language: .en)
        }
        let mixed = AIClient.ReplyContext(manyEmoji, language: .en, screenTurns: 3)
        check(mixed.turns.count == 11 && mixed.omitted == 7 && mixed.screenTurns == 3,
              "Unicode scalar budget agrees with the service and preserves the uncertain join")
        var long = SavedChat(name: "Taylor")
        for index in 0..<20 {
            long.add(.them, "old \(index) " + String(repeating: "a", count: 1200), language: .es)
        }
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            let turns = input.split(separator: "\n").dropFirst()
            let characters = turns.reduce(0) { $0 + $1.dropFirst("Them: ".count).count }
            check(characters <= 24_000 && turns.count == 20 && turns.contains(where: { $0.hasPrefix("Them: old 19 ") })
                  && turns.last == "Them: último mensaje", "Long saved history stays within the reply budget and keeps the latest message")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: long.thread, language: .es, latest: "último mensaje")
    }

    @MainActor static func checkIncomingRunBudget(_ api: AIClient) async throws {
        var saved = screen(nil, [
            (.them, "Only if I finish early"), (.them, "meet at eight"), (.them, "at the station"),
            (.unknown, "excluded"), (.them, "What time is your train?")
        ]).thread
        for index in 0..<45 { saved.add(.me, "update \(index)", language: .en) }
        let bounded = AIClient.ReplyContext(saved, language: .en)
        check(bounded.omitted == 3 && bounded.turns == Array(saved.turns.dropFirst(3))
              && bounded.turns.first?.gapBefore == true,
              "The 48-turn cutoff drops a partial incoming sequence up to the reviewed omission")
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            check(input.split(separator: "\n").dropFirst().joined(separator: "\n") == ChatThread.transcript(bounded.turns),
                  "The submitted history matches the review without the unqualified invitation")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: saved, language: .en)

        func longExchange(_ first: String, _ last: String) -> ChatThread {
            var chat = screen(nil, [(.them, first), (.them, last)]).thread
            for _ in 0..<3 {
                chat.add(.me, String(repeating: "👍🏽", count: 3000), language: .en, deduplicate: false)
            }
            chat.add(.me, String(repeating: "x", count: 6000 - last.unicodeScalars.count), language: .en)
            return chat
        }
        let partial = longExchange("Only if I finish early", "meet at eight")
        StubHTTP.respond = { _ in preconditionFailure("An incomplete reply target must stay local") }
        let chat = Conversation { _ in preconditionFailure("Do not start a request without the full target") }
        chat.reply(to: nil, using: partial, with: Preferences())
        check(chat.coachError?.contains("shorter exchange") == true && !chat.canRetry && !chat.isBusy,
              "When 24,000 scalars cut the only incoming sequence, ask for a shorter exchange")
        await rejected("Direct coaching also rejects a truncated target locally", contains: AIClient.missingContext) {
            _ = try await api.coaching(for: partial, language: .en)
        }
        let stop = longExchange("please don't", "contact me again")
        let advice = try await api.coaching(for: stop, language: .en)
        check(advice.replies.isEmpty && advice.read.contains("stop messaging"),
              "A split explicit stop still takes precedence over the request budget")

        let line = String(repeating: "👍🏽", count: 600)
        let reviewed = screen(nil, (0..<20).map { _ in (.them, line) }).thread
        var overlap = ChatThread()
        overlap.add(.them, "Earlier message", language: .en)
        for turn in reviewed.turns {
            overlap.add(.them, turn.text, language: nil, deduplicate: false, followsIncoming: true)
        }
        let approved = AIClient.ReplyContext(overlap, language: .en, reviewedScreen: reviewed)
        check(approved.turns.count == 20 && approved.omitted == 1 && approved.screenTurns == nil,
              "A full reviewed screen survives a cutoff at the start of its overlap with saved history")
    }

    static func checkCapturedReply(_ api: AIClient) async throws {
        var saved = SavedChat(name: "Alex")
        saved.add(.them, "Ahora vivo cerca del centro.", language: .es)
        saved.add(.them, "¿Puedes venir a mi barrio?", language: .es)
        saved.add(.me, "Podemos vernos cerca del parque.", language: .es)
        let captured = screen("Alex", [
            (.them, "¿Puedes venir a mi barrio?"),
            (.me, "Podemos vernos cerca del parque."),
            (.them, "Perfecto, ¿a qué hora?")
        ])
        let continued = CaptureContinuation.build(archive: saved.thread, capture: captured)
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            let turns = input.split(separator: "\n").dropFirst()
            check(turns.elementsEqual([
                "Them: Ahora vivo cerca del centro.",
                "Them: ¿Puedes venir a mi barrio?",
                "Me: Podemos vernos cerca del parque.",
                "Them: Perfecto, ¿a qué hora?"
            ]), "A contextual reply sends reviewed screen messages and selected history in order")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: continued.thread, language: .es)

        let fresh = screen("Alex", [(.them, "¿Traigo algo para cenar?"), (.me, "Yo llevo el pan.")])
        let unstitched = CaptureContinuation.build(archive: saved.thread, capture: fresh)
        check(unstitched.outcome == .noReliableOverlap, "A new scene with no overlap stays a separate source")
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            if let history = input.range(of: "Saved history"), let screen = input.range(of: "Reviewed screen") {
                check(history.upperBound < screen.lowerBound, "The request labels saved history and reviewed screen separately")
                let earlier = input[history.upperBound..<screen.lowerBound]
                let current = input[screen.upperBound...]
                check(earlier.contains("Them: ¿Puedes venir a mi barrio?") && !earlier.contains("cenar")
                      && current.contains("Them: ¿Traigo algo para cenar?") && current.contains("Me: Yo llevo el pan.")
                      && !current.contains("barrio") && !current.contains("parque"),
                      "Unstitched context keeps the current screen in order without assigning archived lines to it")
            } else {
                preconditionFailure("Unstitched request must label both history sources")
            }
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: unstitched.thread, language: .es, unstitchedScreenTurns: fresh.thread.turns.count)
    }

    static func checkFullScreenBudget(_ api: AIClient) async throws {
        var saved = SavedChat(name: "Alex")
        for index in 0..<12 {
            saved.add(.them, "archived message \(index)", language: .es)
        }
        let capture = screen("Alex", (0..<24).map { (.them, "visible message \($0)") })
        let continued = CaptureContinuation.build(archive: saved.thread, capture: capture)
        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            let sections = input.components(separatedBy: "Reviewed screen\n")
            check(sections.count == 2 && sections[0].contains("Saved history\n"),
                  "A full screenshot with a gap preserves both context sections")
            let savedRows = sections[0].split(separator: "\n").filter { $0.hasPrefix("Them: archived message ") }
            let currentRows = sections[1].split(separator: "\n")
            let expectedSaved = (0..<12).map { Substring("Them: archived message \($0)") }
            let expectedCurrent = (0..<24).map { Substring("Them: visible message \($0)") }
            check(savedRows == expectedSaved && currentRows == expectedCurrent,
                  "An unstitched full screen uses all twelve approved messages and the full visible screen")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: continued.thread, language: .es,
                                   unstitchedScreenTurns: capture.thread.turns.count)

        StubHTTP.respond = { req in
            let input = try messages(req)[1]["content"]!
            let rows = input.split(separator: "\n").dropFirst()
            check(rows.count == 24 && rows.first == "Them: visible message 0" && rows.last == "Them: visible message 23",
                  "A screenshot reply on its own can use the full screen budget")
            return (200, try envelope(coachPayload))
        }
        _ = try await api.coaching(for: capture.thread, language: .es)
    }

    static func checkErrors(_ api: AIClient, session: URLSession) async {
        for (code, hint) in [(400, "process this message"), (401, "temporarily unavailable"), (402, "temporarily unavailable"),
                             (403, "temporarily unavailable"), (404, "temporarily unavailable"),
                             (429, "NextBubble is busy"), (503, "temporarily unavailable")] {
            StubHTTP.respond = { _ in (code, Data()) }
            await rejected("Handle HTTP \(code)", contains: hint) {
                _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
            }
        }
        // OpenAI's own error code decides the message: no credit and too many requests are both 429.
        let noCredit = Data(#"{"error":{"message":"You exceeded your current quota, please check your plan and billing details.","type":"insufficient_quota","code":"insufficient_quota"}}"#.utf8)
        StubHTTP.respond = { _ in (429, noCredit) }
        await rejected("No API credit explained while streaming", contains: "AI help is temporarily unavailable") {
            _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
        }
        do {
            _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
            check(false, "Expected quota failure")
        } catch {
            check(!error.localizedDescription.contains("You exceeded"), "Never echo provider text that may include private input")
        }
        await rejected("No API credit explained for reply ideas", contains: "AI help is temporarily unavailable") {
            _ = try await api.coaching(for: ChatThread(), language: .es, latest: "hola")
        }
        let noCreditsWording = Data(#"{"error":{"message":"You have no credits remaining. Add credits to continue using the API.","type":"requests","code":"rate_limit_exceeded"}}"#.utf8)
        StubHTTP.respond = { _ in (429, noCreditsWording) }
        await rejected("Empty balance recognized from OpenAI's wording", contains: "AI help is temporarily unavailable") {
            _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
        }
        let tooFast = Data(#"{"error":{"message":"Rate limit reached for requests","type":"requests","code":"rate_limit_exceeded"}}"#.utf8)
        StubHTTP.respond = { _ in (429, tooFast) }
        await rejected("Rate limit is not called a billing problem", contains: "NextBubble is busy") {
            _ = try await api.translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
        }
        StubHTTP.respond = { _ in preconditionFailure("Validation should happen before any request") }
        await rejected("Missing key caught locally", contains: "set up AI help") {
            _ = try await AIClient(settings: Preferences(), session: session)
                .translate("hi", direction: Direction(from: .en, to: .es)) { _ in }
        }
        await rejected("Missing key caught before reply ideas", contains: "set up AI help") {
            _ = try await AIClient(settings: Preferences(), session: session).coaching(for: ChatThread(), language: .es)
        }
        await rejected("Empty input caught locally", contains: "text") {
            _ = try await api.translate(" ", direction: Direction(from: .en, to: .es)) { _ in }
        }
        await rejected("Oversized input caught locally", contains: "shorter") {
            _ = try await api.translate(String(repeating: "x", count: 6001), direction: Direction(from: .es, to: .en)) { _ in }
        }
    }

    // MARK: Conversation flow

    @MainActor
    static func checkSwitchedConversation(session: URLSession, prefs: Preferences) async throws {
        let chat = Conversation { settings in AIClient(settings: settings, session: session, readPreferences: { settings }) }
        let lock = NSLock()
        var pending: (() -> Void)?
        var saved = SavedChat(name: "Alex")
        saved.add(.them, "¿Nos vemos en el museo?", language: .es)
        StubHTTP.respond = { req in
            let request = try messages(req)
            let input = request[1]["content"]!
            var result = coachPayload
            if input.contains("¿Llegas a las nueve?") {
                check(input.contains("Them: ¿Nos vemos en el museo?"), "An explicit selection supplies saved context")
                result["read"] = "Read for Alex"
                return (201, try envelope(result))
            }
            check(input.split(separator: "\n").dropFirst().elementsEqual(["Them: ¿Quieres tomar algo?"]),
                  "A quick reply in a different chat sends only its current message")
            result["read"] = "Read for the current chat"
            return (200, try envelope(result))
        }
        StubHTTP.delayDelivery = { status, deliver in
            guard status == 201 else { return false }
            let loop = CFRunLoopGetCurrent()
            lock.withLock {
                pending = {
                    CFRunLoopPerformBlock(loop, "kCFRunLoopDefaultMode" as CFString, deliver)
                    CFRunLoopWakeUp(loop)
                }
            }
            return true
        }
        defer { StubHTTP.delayDelivery = nil; chat.reset() }
        chat.reply(to: "¿Llegas a las nueve?", using: saved.thread, with: prefs)
        for _ in 0..<300 where lock.withLock({ pending == nil }) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let release = lock.withLock { pending }
        check(release != nil && chat.thinking, "First chat reply is in flight before switching")

        chat.reset()
        check(chat.coaching == nil && !chat.thinking, "A session reset immediately clears the old reply")
        chat.reply(to: "¿Quieres tomar algo?", with: prefs)
        for _ in 0..<300 where chat.thinking { try await Task.sleep(nanoseconds: 10_000_000) }
        check(chat.coaching?.read == "Read for the current chat", "New chat reply succeeds with its own context")
        release?()
        try await Task.sleep(nanoseconds: 100_000_000)
        check(chat.coaching?.read == "Read for the current chat" && chat.coachError == nil && !chat.thinking,
              "Delayed result from the prior chat stays out of the current reply")
    }

    @MainActor
    static func checkFlow(session: URLSession, prefs: Preferences) async throws {
        let practice = ["A PRACTICE CHAT"] + ChatCapture.practiceMessages
        check(ChatCapture.isPracticeScreen(practice), "The Share extension recognizes the complete setup exercise")
        for i in practice.indices {
            var partial = practice
            partial.remove(at: i)
            check(!ChatCapture.isPracticeScreen(partial), "A partial conversation cannot complete setup")
        }
        check(!ChatCapture.isPracticeScreen(Array(practice.reversed())), "The exercise must arrive in order")
        let offline = Conversation { _ in preconditionFailure("An offline rehearsal must not create an AI client") }
        for sample in KeyboardPracticeSample.allCases {
            offline.rehearse(sample)
            offline.requestGuidance()
            check(!offline.isBusy && offline.practice == sample && offline.source == sample.message
                  && offline.coaching?.replies.count == 3 && offline.coaching?.nextMove.isEmpty == false,
                  "Practice provides local replies and guidance without a key")
            check(offline.coaching?.replies.allSatisfy { $0.meaning.isEmpty == (sample == .plans) } == true,
                  "Only bilingual practice adds a meaning to each reply")
            offline.reset()
            check(offline.practice == nil && offline.coaching == nil && offline.source.isEmpty,
                  "Reset clears the sample before using another conversation")
        }
        let chat = Conversation { settings in AIClient(settings: settings, session: session, readPreferences: { settings }) }
        let lock = NSLock()
        var translations = 0
        var replies = 0
        // Keep the message the keyboard labels as the source in the request.
        // A series of follow-ups can consume either the turn or Unicode budget.
        StubHTTP.respond = { _ in
            lock.withLock { replies += 1 }
            return (200, try envelope(coachPayload))
        }
        var overTurns = ChatThread()
        overTurns.add(.them, "Are you still around?", language: .en)
        for i in 0..<48 { overTurns.add(.me, "update \(i)", language: .en) }
        var overText = ChatThread()
        overText.add(.them, "Are you still around?", language: .en)
        for i in 0..<20 {
            overText.add(.me, "update \(i) " + String(repeating: "a", count: 1200), language: .en)
        }
        for thread in [overTurns, overText] {
            chat.reply(to: nil, using: thread, with: prefs)
            chat.retryApprovedContext()
            for _ in 0..<300 where chat.thinking { try await Task.sleep(nanoseconds: 10_000_000) }
            check(chat.coaching == nil && chat.coachError != nil && chat.retryBlocked && !chat.canRetry &&
                  lock.withLock { replies == 0 }, "Do not answer only my own messages after their question falls outside the budget")
        }
        var boundary = ChatThread()
        boundary.add(.them, "Please stop messaging me", language: .en)
        for i in 0..<48 { boundary.add(.me, "update \(i)", language: .en) }
        chat.reply(to: nil, using: boundary, with: prefs)
        chat.requestGuidance()
        check(chat.coaching?.replies.isEmpty == true && !chat.thinking && chat.coachError == nil &&
              lock.withLock { replies == 0 }, "A missing no-contact line still stops suggestions locally")
        let fits = overTurns.prefix(48)
        chat.reply(to: nil, using: fits, with: prefs)
        for _ in 0..<300 where chat.thinking { try await Task.sleep(nanoseconds: 10_000_000) }
        check(chat.coaching?.replies.count == 3 && chat.replyContext?.turns == fits.turns &&
              lock.withLock { replies == 1 }, "The oldest eligible question stays in all 48 approved turns")
        chat.reply(to: "Can you call?", using: overTurns, with: prefs)
        for _ in 0..<300 where chat.thinking { try await Task.sleep(nanoseconds: 10_000_000) }
        check(chat.coaching?.replies.count == 3 && chat.replyContext?.turns.last?.text == "Can you call?" &&
              lock.withLock { replies == 2 }, "A new incoming line restores the normal reply path")
        lock.withLock { replies = 0 }
        chat.reset()
        var neutral = prefs
        neutral.myTexts = "private example"
        var groupFacts = ChatThread()
        groupFacts.add(.them,"Correction, Tuesday 2:30 to 4:30",language:.en)
        groupFacts.add(.me,"Main building front desk",language:.en)
        StubHTTP.respond = { req in
            let raw = try messages(req).compactMap { $0["content"] }.joined(separator:" ")
            check(raw.contains("Tuesday 2:30 to 4:30") && raw.contains("Main building front desk")
                && raw.contains("different group") && !raw.contains("private example") && !raw.contains("private reasonXYZ"),
                  "Group drafts use selected facts and omit the developer voice and biography")
            return (200, try envelope(coachPayload))
        }
        neutral.aboutMe = "private reasonXYZ"
        chat.draftGroupRequest(from: groupFacts, with: neutral)
        for _ in 0..<300 where chat.thinking { try await Task.sleep(nanoseconds: 10_000_000) }
        check(chat.coaching?.replies.count == 3 && chat.replyContext?.turns == groupFacts.turns,
              "Group drafting keeps selected messages in order")
        chat.reset()
        var finishedWith: String?
        StubHTTP.respond = { req in
            if try body(of: req)["stream"] as? Bool == true {
                lock.withLock { translations += 1 }
                return (200, stream)
            }
            lock.withLock { replies += 1 }
            return (200, try envelope(coachPayload))
        }
        defer { chat.reset() }
        chat.translateOnly("are you free tonight?", origin: .writing, with: prefs) { finishedWith = $0 }
        for _ in 0..<300 where finishedWith == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        check(finishedWith == "Fancy a drink?" && chat.coaching == nil && !chat.thinking,
              "Draft translation only streams the translation")
        chat.translateOnly("¿Te apetece tomar algo?", origin: .incoming, with: prefs)
        for _ in 0..<300 where chat.translating { try await Task.sleep(nanoseconds: 10_000_000) }
        check(chat.finished && lock.withLock({ translations == 2 && replies == 0 }),
              "Translating either way only makes one translation request per action")

        var saved = SavedChat(name: "Alex")
        saved.add(.them, "Est-ce que tu veux prendre un café avec moi demain ?", language: nil)
        chat.reply(to: nil, using: saved.thread, with: prefs)
        check(chat.replyLanguage == .fr && chat.direction == nil, "A saved chat supplies the language for a follow-up")
        for _ in 0..<300 where chat.thinking { try await Task.sleep(nanoseconds: 10_000_000) }
        check(chat.coaching?.replies.count == 3 && lock.withLock({ translations == 2 && replies == 1 }),
              "Reply suggestions can use saved history without running translation")
    }

    static func identicalPracticeOptions() {
        let line = "Let me check and get back to you."
        func decide(_ rewrite: String) -> PracticeFeedback {
            PracticeFeedback(versions: [line, line], selected: 0, rewrite: rewrite, language: .en)
        }
        for text in ["", line, " " + line + " ", "call me at 123456"] {
            let item = decide(text)
            check(item.correction == nil && item.sample == nil && !item.hasPreference,
                  "Identical versions cannot create a preference, copy or private example")
        }
        let revised = decide("lemme check and get back to you")
        check(revised.correction?.before == line && revised.correction?.after == "lemme check and get back to you"
              && !revised.hasPreference && revised.sample == nil,
              "An edit of the one shared version is a correction, never a vote")
        var state = EditMemory()
        state.learnPractice([], feedback: revised)
        check(state.pairs.isEmpty, "A single-version edit requires consent")
        state.setEnabled(true)
        state.learnPractice([], feedback: revised)
        check(state.pairs.count == 1 && state.pairs.first?.source == .practice && state.hasPractice && !state.hasPracticePatterns,
              "The exercise saves only the eligible correction")
    }

    static func main() async throws {
        identicalPracticeOptions()
        try checkSettings()
        checkDetection()
        try await checkClipboardAndDrafts()
        try checkSavedChats()
        checkCaptureContinuation()

        var prefs = Preferences(preferredLanguages: ["en-US", "es-ES"])
        prefs.apiKey = "fixture"
        prefs.thinkFirst = false  // Single-pass fixtures. checkThinkFirst also covers the unset default.
        prefs.model = "test-model"
        prefs.aboutMe = "32, Eixample, can host"
        prefs.myTexts = "buscas ya?\nmas foto?\n\n"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubHTTP.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let api = AIClient(settings: prefs, session: session, readPreferences: { prefs })
        try await checkTranslation(api)
        try await checkConversationHelp(session: session)
        try await checkCoaching(api)
        try await checkThinkFirst(session: session, prefs: prefs)
        try await checkReplyComparison(session: session, prefs: prefs)
        try await checkScreenTrust()
        try await checkScreenCapture(api)
        try await checkContextBounds(api)
        try await checkIncomingRunBudget(api)
        try await checkCapturedReply(api)
        try await checkFullScreenBudget(api)
        await checkErrors(api, session: session)
        try await checkFlow(session: session, prefs: prefs)
        try await checkSwitchedConversation(session: session, prefs: prefs)
        print("All checks passed.")
    }
}
