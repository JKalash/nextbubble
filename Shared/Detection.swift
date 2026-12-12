import Foundation
import NaturalLanguage

/// Picks the direction on the phone, instantly, without asking the AI.
enum LanguageDetector {
    // Too short or too international to call.
    private static let neutral: Set<String> = ["ok", "okay", "k", "lol", "haha", "hahaha", "hmm", "mmm", "yes", "no"]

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
        guard !neutral.contains(normalized), normalized.contains(where: \.isLetter), !containsArabizi(normalized),
              let best = scores(text, pair: languages).max(by: { $0.value < $1.value }) else { return nil }
        let letters = text.filter(\.isLetter).count
        let needed = letters < 6 ? 0.9 : 0.65
        return best.value >= needed ? best.key : nil
    }
}

/// Decides whether copied text looks like a chat message worth auto-translating.
enum ClipboardFilter {
    static func allows(_ text: String) -> Bool {
        let plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...6000).contains(plain.count), plain.rangeOfCharacter(from: .letters) != nil else { return false }
        let patterns = [
            #"(?i)\b(?:[a-z][a-z0-9+.-]*://|www\.|[\w-]+(?:\.[\w-]+)+\b)"#,
            #"(?i)\b(?:otp|passcode|verification code|security code|one.time code|código de (?:acceso|seguridad|verificación))\b"#,
            #"\b\d(?:[ -]?\d){3,}\b"#,
            #"(?i)\b(?=[a-z0-9]*[a-z])(?=[a-z0-9]*\d)[a-z0-9]{4,16}\b"#,
            #"(?i)^[a-z0-9_-]*\d[a-z0-9_-]*$"#,
            #"^[A-Z]{5,12}$"#,
            #"(?i)\b(?:sk-(?:proj-)?[a-z0-9_-]{6,}|(?:code|código)\s*[:=]\s*\S+)"#,
            #"^[A-Za-z0-9_+/=-]{24,}$"#
        ]
        return patterns.allSatisfy { plain.range(of: $0, options: .regularExpression) == nil }
    }
}
