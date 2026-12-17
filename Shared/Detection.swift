import Foundation
import NaturalLanguage

/// Picks the direction on the phone, instantly, without asking the AI.
enum LanguageDetector {
    // Too short or too international to call.
    private static let neutral: Set<String> = ["ok", "okay", "k", "lol", "haha", "hahaha", "hmm", "mmm", "yes", "no"]

    // Use only for an isolated copy. A confirmed exchange may already contain the question.
    private static let acknowledgements: Set<String> = [
        "yeah", "yea", "yep", "yup", "yes", "sure", "maybe", "ok", "okay", "k",
        "sí", "si", "vale", "claro", "oui", "ouais", "d'accord", "sì", "va bene", "sim", "ja"
    ]

    // A reaction can decorate a short answer without supplying the missing
    // question. Trim only the edges of a local comparison, never the chat.
    // Keycaps, clocks, locations and other emoji can be the actual answer.
    private static let reactions = Set("😅😂🤣🥲😊🙂🙃😬😆😁😀😄😃😌😉🤭🤔😳🥹🥺😩😭😢😔😕😐😶🙄😏😎😍🥰😘🤗😋😜😝🫠🫣👀❤💕💗💖🫶👍👌🙏🙌👏".unicodeScalars)

    private static func answerDecoration(_ character: Character) -> Bool {
        character.isWhitespace || "¡!¿?.,…".contains(character) || isReaction(character)
    }

    static func isReaction(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard let first = scalars.first, reactions.contains(first) else { return false }
        return scalars.dropFirst().allSatisfy { $0.properties.isEmojiModifier || $0.value == 0xFE0F }
    }

    static func needsEarlierMessage(_ text: String) -> Bool {
        guard text.utf8.count <= 96 else { return false }
        var answer = text[...]
        while let first = answer.first, answerDecoration(first) { answer.removeFirst() }
        while let last = answer.last, answerDecoration(last) { answer.removeLast() }
        return acknowledgements.contains(answer.lowercased().replacingOccurrences(of: "’", with: "'"))
    }

    // Entire, unambiguous requests only. A quoted sentence, negation, temporary
    // limit, or question needs the wider exchange and must not match by substring.
    static func explicitStop(_ text: String) -> Bool {
        guard text.utf8.count <= 160 else { return false }
        let plain = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!¡…")))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return plain.range(of:stopRequest, options:.regularExpression) != nil
    }

    // Keep split negation and reported speech in context. A separate
    // complete stop still stands after unrelated conversation.
    static func explicitStop(in incoming: ArraySlice<Turn>) -> Bool {
        // Find the longest complete request at the end of the run. Looking
        // only at the whole run loses "we're done" / "don't" / "text me".
        // Never skip a leading "please" to evade the attribution check.
        var requestStart: Int?
        var suffix = ""
        for i in incoming.indices.reversed() {
            let text = incoming[i].text
            guard text.utf8.count + suffix.utf8.count + (suffix.isEmpty ? 0 : 1) <= 160 else { break }
            suffix = suffix.isEmpty ? text : text + " " + suffix
            if explicitStop(suffix) { requestStart = i }
        }
        guard let start = requestStart else { return false }
        let lead = incoming[..<start].suffix(5).map(\.text).joined(separator: " ")
            .lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // A quotation can open on the previous line. A completed quote
        // earlier in the exchange still allows a separate direct request.
        if lead.range(of: #"(?:[“‘«]|(?:^|[\s:])["'])$"#, options: .regularExpression) != nil { return false }
        let cue = lead.trimmingCharacters(in: CharacterSet(charactersIn: " :,.!…\""))
        return cue.range(of: stopQualifier, options: .regularExpression) == nil
    }

    // Only the words immediately introducing the request qualify it.
    // "I never said / leave me alone" reports words, while "I already
    // said / leave me alone" repeats a real boundary.
    private static let stopQualifier: String = {
        let cues = [
            #"(?:don'?t|do not|never)(?: ever)*"#,
            #"(?:never|didn'?t|did not|wouldn'?t|would not) (?:say|said|write|wrote|mean|meant|tell you|told you)"#,
            #"(?:he|she|they) (?:said|says|wrote|texted|replied|responded)(?: to me)?"#,
            #"(?:tell|told|asked) (?:me|him|her|them)"#,
            #"(?:no|nunca|jamas) (?:dije|escribi|quise decir)"#,
            #"(?:me|le|les) (?:dijo|escribio)(?: que)?"#,
            #"(?:il|elle|on|ils|elles) (?:m'a |a |ont )?(?:dit|ecrit|repondu)|je n'ai (?:pas|jamais) dit"#,
            #"(?:mi ha|ha|non ho|non ho mai) (?:detto|scritto|risposto)"#,
            #"(?:ele |ela |me |ele me |ela me )?(?:disse|escreveu|respondeu)|(?:nunca|nao) disse"#,
            #"(?:er|sie) (?:hat |hat mir |haben )?(?:gesagt|geschrieben|sagte|schrieb|sagt)|ich habe (?:nie|nicht) gesagt"#
        ]
        return #"(?:^|\s)(?:"# + cues.joined(separator: "|") + ")$"
    }()

    private static let stopRequest: String = {
        // Keep the introduction narrow. Dropping an arbitrary first sentence
        // could turn reported speech into an instruction to the sender.
        let closing = #"^(?:(?:i want (?:this to end|to end this)|quiero (?:cerrar|terminar) esto)[.!…]+ *)?"#
        let courtesy = #"(?:please|pls|por favor|s'il te plait|per favore|bitte)"#
        let polite = "(?:" + courtesy + ",? )?"
        let negative = #"(?:do not|don'?t)"#
        let requests = [
            #"stop (?:messaging|contacting|texting) me"#,
            negative + #"(?: ever)? (?:message|contact|text) me(?: again| anymore)?"#,
            "i " + negative + #" want (?:any )?more (?:texts|messages) from you"#,
            "leave me alone",
            #"(?:te pido que )?(?:no me (?:escribas|contactes) mas|no vuelvas a (?:escribirme|contactarme))"#,
            #"no quiero que me (?:escribas|contactes) mas"#,
            "no quiero recibir mas mensajes tuyos",
            #"deja de (?:escribirme|contactarme)"#, "dejame en paz",
            #"ne (?:m'ecris|me contacte) plus"#, "laisse-moi tranquille",
            #"non (?:scrivermi|contattarmi) piu"#, "lasciami in pace",
            #"nao me (?:escreva|escrevas|mande mensagens|mandes mensagens) mais"#,
            "para de me mandar mensagens", "deixa-me em paz", "me deixa em paz",
            #"schreib(?:e)? mir nicht mehr"#, "kontaktier mich nicht mehr", "lass mich in ruhe"
        ]
        return closing + polite + "(?:" + requests.joined(separator:"|") + ")(?:,? " + courtesy + ")?$"
    }()

    // Texting shorthand that the system recognizer often misreads.
    private static let shorthand: [ChatLanguage: Set<String>] = [
        .es: ["q", "xq", "pq", "porq", "tmb", "tb", "tbn", "ntp", "dnd", "bn", "xfa", "porfa",
              "vdd", "tqm", "sip", "nop", "wey", "güey", "neta", "chido", "vale", "tio", "tío"],
        .en: ["u", "ur", "wyd", "hmu", "lmao", "rn", "ngl", "idk", "tbh", "omg", "btw", "wbu",
              "hbu", "yeah", "yea", "nah", "dtf", "nsa", "pic", "pics", "wanna", "gonna", "bro"]
    ]

    // The screenshot extension also uses this detector, without the private voice bank.
    // Keep digits inside words. A time like "3am" or an arbitrary code isn't evidence.
    private static let arabiziWords: Set<Substring> = [
        "kifak", "kifik", "kifkon", "shu", "shou", "habibi", "habibti", "7abibi", "7abibti",
        "yalla", "yala", "mni7", "mne7", "mnih", "kteer", "ktir", "ta3mel", "ta3mle",
        "baddi", "badde", "baddak", "baddik", "baddna", "ma3ak", "ma3ik", "ma3",
        "hala2", "halla2", "ba3d", "ba3den", "ra7", "2e2dar", "3layye", "3layi",
        "khalas", "tayeb", "wallah", "ya3ne", "bukra", "bokra", "lyom", "sa7tein"
    ]
    private static let arabiziHints: Set<Substring> = ["bas", "mesh", "mish", "msh", "ana", "enta", "inti", "abel"]

    static func knownSpelling(_ token: String) -> Bool {
        arabiziWords.contains(token.lowercased()[...])
    }

    /// A single familiar digit spelling is a weak style signal only. Never
    /// use this to switch languages or relax automatic clipboard screening.
    static func usesArabiziSpelling(_ text: String) -> Bool {
        containsArabizi(text) || text.lowercased().split { !$0.isLetter && !$0.isNumber }
            .contains { arabiziWords.contains($0) && $0.contains(where: \.isNumber) }
    }

    /// A cue to preserve mixed speech, never permission to upload clipboard contents.
    static func containsArabizi(_ text: String) -> Bool {
        var first: Substring?
        var hasHint = false
        for word in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if arabiziWords.contains(word) {
                if let first, first != word { return true }
                first = word
            } else if arabiziHints.contains(word) {
                hasHint = true
            }
            if first != nil && hasHint { return true }
        }
        return false
    }

    /// Avoid forcing another script or an isolated Arabizi cue into a Latin
    /// language. A single word is not enough to decide that a chat is mixed.
    static func preserveOriginalLanguage(_ text: String) -> Bool {
        if text.range(of: #"[\p{L}&&[^\p{Latin}]]"#, options: .regularExpression) != nil { return true }
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        if words.count == 1, let first = words.first, arabiziWords.contains(first) { return true }
        return containsArabizi(text)
    }

    static func scores(_ text: String, pair: [ChatLanguage]) -> [ChatLanguage: Double] {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = pair.map(\.nl)
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: pair.count)
        var scores = Dictionary(pair.map { ($0, hypotheses[$0.nl] ?? 0) }, uniquingKeysWith: max)

        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        for word in words {
            for language in pair {
                let laugh = language == .es && (word.hasPrefix("jaj") || word.hasPrefix("jej"))
                if laugh || shorthand[language]?.contains(word) == true { scores[language, default: 0] += 0.8 }
            }
        }
        if pair.contains(.es), text.contains(where: { "¿¡ñÑ".contains($0) }) { scores[.es, default: 0] += 1 }

        let total = scores.values.reduce(0, +)
        guard total > 0 else { return scores }
        return scores.mapValues { $0 / total }
    }

    /// Returns the detected language, or `fallback` when the text is too short or mixed to call.
    static func detect(_ text: String, pair: [ChatLanguage], fallback: ChatLanguage) -> ChatLanguage {
        confidentLanguage(in: text, among: pair) ?? fallback
    }

    static func confidentLanguage(in text: String, among languages: [ChatLanguage] = ChatLanguage.allCases) -> ChatLanguage? {
        let normalized = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !neutral.contains(normalized), !needsEarlierMessage(text), normalized.contains(where: \.isLetter),
              !preserveOriginalLanguage(normalized),
              let best = scores(text, pair: languages).max(by: { $0.value < $1.value }) else { return nil }
        let letters = text.filter(\.isLetter).count
        let needed = letters < 6 ? 0.9 : 0.65
        return best.value >= needed ? best.key : nil
    }
}

/// Local screening before automatic requests. A match can still be reviewed
/// on manual paste. Never replace the user's actual text with the scan copy.
enum ClipboardFilter {
    private static let privateValues = [
        #"(?i)\b(?:otp|passcode|password|passphrase|contrase[nñ]a|senha|passwort|kennwort|best[aä]tigungscode|sicherheitscode|zugangscode|code\s+(?:d[’']acc[eè]s|de\s+(?:v[eé]rification|s[eé]curit[eé]))|codice\s+di\s+(?:accesso|sicurezza|verifica)|mot\s+de\s+passe|verification\s+code|security\s+code|one.time\s+code|c[oó]digo\s+de\s+(?:acceso|acesso|seguran[cç]a|verifica[cç][aã]o|seguridad|verificaci[oó]n))\b(?:\s*[:=]\s*\S+|\h*\n\s*\S+)?"#,
        #"(?i)\b(?:sk-(?:proj-)?[a-z0-9_-]{6,}|(?:code|c[oó]digo|pin|token|secret|api[\s_-]?key|access[\s_-]?token)\s*[:=](?:\s*\S+)?)"#,
        #"(?i)\bbearer\s+[a-z0-9._~+/-]{8,}"#,
        #"\b\d(?:[\s\p{Pd}]*\d){3,}\b"#,
        #"(?m)^\h*[A-Za-z0-9_+/=-]{24,}\h*$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    // Digit-heavy chat spellings can resemble codes. Keep them out of automatic
    // capture without rejecting them as explicitly chosen style examples.
    private static let ambiguous = [
        #"(?m)^\h*[A-Z]{5,12}\h*$"#,
        #"(?i)\b(?:[a-z][a-z0-9+.-]*://|www\.|[\w-]+(?:\.[\w-]+)+\b)"#
    ].map { try! NSRegularExpression(pattern: $0) }
    private static let digitTokens = [
        #"(?i)\b(?=[a-z0-9]*[a-z])(?=[a-z0-9]*\d)[a-z0-9]{4,16}\b"#,
        #"(?im)^\h*[a-z0-9_-]*\d[a-z0-9_-]*\h*$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    private static func scanText(_ text: String) -> String {
        // Copies and OCR may contain nonbreaking spaces, fullwidth characters,
        // zero-width separators or directional marks in the middle of a label.
        let normalized = text.precomposedStringWithCompatibilityMapping
        return String(normalized.unicodeScalars.filter { $0.properties.generalCategory != .format })
    }

    private static func matches(_ patterns: [NSRegularExpression], _ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return patterns.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    static func containsPrivateValue(_ text: String) -> Bool {
        matches(privateValues, scanText(text))
    }

    /// Scan before selecting the most recent examples. A label just outside
    /// that window can identify a value inside it. Track offsets in the
    /// normalized copy only, so the original spelling is never rewritten.
    static func privateExampleIndices(_ examples: [String]) -> IndexSet {
        var scan = ""
        var spans: [NSRange] = []
        for example in examples {
            if !spans.isEmpty { scan.append("\n") }
            let line = scanText(example)
            spans.append(NSRange(location: scan.utf16.count, length: line.utf16.count))
            scan.append(line)
        }
        var excluded = IndexSet()
        let range = NSRange(location: 0, length: scan.utf16.count)
        for pattern in privateValues {
            for match in pattern.matches(in: scan, range: range) {
                for (index, span) in spans.enumerated() where NSIntersectionRange(span, match.range).length > 0 {
                    excluded.insert(index)
                }
            }
        }
        return excluded
    }

    /// Only the selection review can use this exception. Every code-like
    /// token must be a known spelling. Links and private values still block it.
    static func canReviewArabiziSelection(_ text: String) -> Bool {
        guard (1...6000).contains(text.unicodeScalars.count), LanguageDetector.containsArabizi(text) else { return false }
        let scan = scanText(text)
        guard !matches(privateValues, scan), !matches(ambiguous, scan) else { return false }
        let range = NSRange(scan.startIndex..., in: scan)
        return digitTokens.allSatisfy { pattern in
            pattern.matches(in: scan, range: range).allSatisfy { match in
                guard let token = Range(match.range, in: scan) else { return false }
                return LanguageDetector.knownSpelling(String(scan[token]).trimmingCharacters(in: .whitespaces))
            }
        }
    }

    static func allows(_ text: String) -> Bool {
        let plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...6000).contains(plain.unicodeScalars.count), plain.rangeOfCharacter(from: .letters) != nil else { return false }
        let scan = scanText(plain)
        return !matches(privateValues, scan) && !matches(ambiguous, scan) && !matches(digitTokens, scan)
    }
}
