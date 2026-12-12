import Foundation

/// Optional local examples ranked by conversation context. Public builds ship without a bank.
final class VoiceBank: Sendable {
    struct Example: Decodable, Equatable {
        let a: String       // app
        let r: Int          // index into relations
        let p: Int          // which chat it came from
        let c: [String]     // last chat lines before my reply ("Them: …" / "Me: …")
        let m: String       // what I sent (several messages are separated by newlines)
        var w: Double? = nil // how recent, 0 (oldest) to 1 (newest)
    }

    /// My habits with one person or kind of person, for picking the draft that's most me.
    struct Habit: Codable, Equatable, Sendable {
        let count: Double               // messages in a row
        let words: Double               // words per message
        let lower: Double               // share starting lowercase
        let emoji: Double               // share with an emoji
        let langs: [String: Double]     // english / spanish / lebanese / arabic
        let leb: [String]               // the only Lebanese words I use with them
    }

    struct File: Decodable {
        let version: Int
        let relations: [String]
        let cards: [String: String]
        let examples: [Example]
        var habits: [String: Habit]? = nil          // per kind of person
        var names: [String?]? = nil                 // chat name per example's p
        var personCards: [String: String]? = nil    // keyed by p, people with enough chats
        var personHabits: [String: Habit]? = nil
    }

    let relations: [String]
    let cards: [String: String]
    let examples: [Example]
    let habits: [String: Habit]
    let personCards: [String: String]
    let personHabits: [String: Habit]
    private let names: [String]                 // folded, "" when unknown
    private let relationOfPerson: [Int: Int]
    private let docs: [[String: Int]]
    private let idf: [String: Double]
    private let norms: [Double]

    static let closestCount = 16
    static let typicalCount = 6

    /// Loaded once, on first use. Nil if the app was built without a bank.
    static let shared: VoiceBank? = {
        guard let url = Bundle.main.url(forResource: "VoiceBank", withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return try? VoiceBank(data: data)
    }()

    convenience init(data: Data) throws {
        self.init(file: try JSONDecoder().decode(File.self, from: data))
    }

    init(file: File) {
        relations = file.relations
        cards = file.cards
        examples = file.examples
        habits = file.habits ?? [:]
        personCards = file.personCards ?? [:]
        personHabits = file.personHabits ?? [:]
        names = (file.names ?? []).map { $0.map(Self.folded) ?? "" }
        var relationOfPerson: [Int: Int] = [:]
        for e in file.examples where relationOfPerson[e.p] == nil { relationOfPerson[e.p] = e.r }
        self.relationOfPerson = relationOfPerson
        docs = file.examples.map { Self.counts(Self.words($0.c.suffix(2).joined(separator: " "))) }
        var df: [String: Int] = [:]
        for doc in docs { for word in doc.keys { df[word, default: 0] += 1 } }
        let total = Double(max(1, docs.count))
        let idf = df.mapValues { log(total / Double(1 + $0)) + 1 }
        self.idf = idf
        norms = docs.map { Self.norm($0, idf) }
    }

    // MARK: Finding similar moments

    /// Lowercase, accents folded, words and emoji.
    static func words(_ text: String) -> [String] {
        let folded = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        var out: [String] = [], word = ""
        for scalar in folded.unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) || scalar == "'" {
                word.unicodeScalars.append(scalar)
                continue
            }
            if !word.isEmpty { out.append(word); word = "" }
            if scalar.properties.isEmojiPresentation { out.append(String(scalar)) }
        }
        if !word.isEmpty { out.append(word) }
        return out
    }

    private static func counts(_ words: [String]) -> [String: Int] {
        var c: [String: Int] = [:]
        for w in words { c[w, default: 0] += 1 }
        return c
    }

    private static func norm(_ doc: [String: Int], _ idf: [String: Double]) -> Double {
        let sum = doc.reduce(0.0) { $0 + pow(Double($1.value) * (idf[$1.key] ?? 1), 2) }
        return sum > 0 ? sqrt(sum) : 1
    }

    static func folded(_ name: String) -> String {
        words(name).filter { $0.unicodeScalars.allSatisfy(\.isASCII) }.joined(separator: " ")
    }

    /// Which of my chats are with this person, from the chat's name ("Dana Example", "Dana", "Mum").
    /// Only a clear match counts: a full name, or a first name that points to one kind of person.
    func people(named name: String?) -> Set<Int> {
        guard let name, case let query = Self.folded(name), query.count >= 3 else { return [] }
        let exact = Set(names.indices.filter { names[$0] == query })
        if !exact.isEmpty { return exact }
        guard let first = query.split(separator: " ").first, first.count >= 3 else { return [] }
        let byFirst = Set(names.indices.filter { names[$0].split(separator: " ").first == first })
        let kinds = Set(byFirst.compactMap { relationOfPerson[$0] })
        return byFirst.count <= 3 && kinds.count == 1 ? byFirst : []
    }

    /// The kind of person these chats are with.
    func relation(of people: Set<Int>) -> String? {
        let kinds = Set(people.compactMap { relationOfPerson[$0] })
        return kinds.count == 1 ? kinds.first.map { relations[$0] } : nil
    }

    /// The person's own habits when there's enough of their chat, else the kind of person's.
    func habit(relation: String?, people: Set<Int> = []) -> Habit? {
        if let own = mostCovered(people, in: personHabits) { return own }
        return target(relation).flatMap { habits[$0] }
    }

    private func mostCovered<T>(_ people: Set<Int>, in table: [String: T]) -> T? {
        let counts = examples.reduce(into: [Int: Int]()) { if people.contains($1.p) { $0[$1.p, default: 0] += 1 } }
        return people.filter { table[String($0)] != nil }.max { counts[$0, default: 0] < counts[$1, default: 0] }
            .flatMap { table[String($0)] }
    }

    func relationIndex(_ relation: String?) -> Int? {
        guard let relation = relation?.lowercased(), !relation.isEmpty else { return nil }
        return relations.firstIndex { $0.lowercased() == relation }
            ?? relations.firstIndex { $0.lowercased().contains(relation) || relation.contains($0.lowercased()) }
    }

    /// The closest moments (favouring this kind of person, then this app), plus typical replies to them.
    func pick(app: String?, relation: String?, people: Set<Int> = [], context: [String],
              closest: Int = closestCount, typical: Int = typicalCount) -> (closest: [Example], typical: [Example]) {
        let target = relationIndex(relation)
        let kindBonus = people.isEmpty ? 0.6 : 0.35
        let app = app?.lowercased()
        let query = Self.counts(Self.words(context.suffix(2).joined(separator: " ")))
        let queryNorm = Self.norm(query, idf)
        var scored: [(Double, Int)] = []
        scored.reserveCapacity(examples.count)
        for (i, doc) in docs.enumerated() {
            var dot = 0.0
            for (word, count) in query {
                if let other = doc[word] { dot += Double(count * other) * pow(idf[word] ?? 1, 2) }
            }
            let e = examples[i]
            let bonus = (people.contains(e.p) ? 0.6 : 0) + (target == e.r ? kindBonus : 0)
                + (app == e.a.lowercased() ? 0.15 : 0) + 0.1 * (e.w ?? 0.5)   // my style drifts: newer counts more
            scored.append((dot / (queryNorm * norms[i]) + bonus, i))
        }
        scored.sort { $0.0 > $1.0 }
        var chosen: [Example] = [], used = Set<Int>(), perChat: [Int: Int] = [:]
        for (_, i) in scored where chosen.count < closest {
            let e = examples[i]
            guard perChat[e.p, default: 0] < 6 else { continue }   // no single chat dominates
            chosen.append(e); used.insert(i); perChat[e.p, default: 0] += 1
        }
        // Typical replies: spread evenly over this person's history, so the pick is stable.
        let own = people.isEmpty ? [] : examples.indices.filter { !used.contains($0) && people.contains(examples[$0].p) }
        let pool = own.count >= typical * 4 ? own
            : examples.indices.filter { !used.contains($0) && (target == nil || examples[$0].r == target) }
        let step = max(1, pool.count / max(1, typical))
        let typicalPicks = stride(from: 0, to: pool.count, by: step).prefix(typical).map { examples[pool[$0]] }
        return (chosen, typicalPicks)
    }

    // MARK: Prompt

    /// The voice section of a system prompt.
    func voicePrompt(app: String?, relation: String?, people: Set<Int> = [], context: [String],
                     closest: Int = closestCount, typical: Int = typicalCount) -> String {
        let (near, usual) = pick(app: app, relation: relation, people: people, context: context,
                                 closest: closest, typical: typical)
        let card = mostCovered(people, in: personCards) ?? target(relation).flatMap { cards[$0] }
        var lines = [
            "Write exactly the way I text. Not an assistant, not a better version of me: me.",
            "Copy my length, spelling, slang, abbreviations, capitals, punctuation, emoji and language mixing. When the style notes above and my real messages disagree, follow my real messages.",
            "Write exactly one message, on one line, with no 'Me:'. My examples sometimes show several messages in a row: copy how they sound, not how many there are.",
            Self.lebaneseRule,
            ""
        ]
        if let card, !card.isEmpty { lines += ["How I text \(relation ?? "this person"):", card, ""] }
        lines.append("How I actually replied in similar moments (Them = the other person):")
        for e in near {
            lines.append("---")
            lines.append(e.c.isEmpty ? "(I'm starting the conversation)" : e.c.joined(separator: "\n"))
            lines += e.m.split(separator: "\n").map { "Me: " + $0.trimmingCharacters(in: .whitespaces) }
        }
        if !usual.isEmpty {
            lines.append("")
            lines.append("More of my typical replies to them:")
            lines += usual.map { "- " + $0.m.replacingOccurrences(of: "\n", with: " / ") }
        }
        return lines.joined(separator: "\n")
    }

    private func target(_ relation: String?) -> String? {
        relationIndex(relation).map { relations[$0] }
    }

    // MARK: Which draft is most me

    static let lebaneseRule = "Lebanese: only the Lebanese words listed for this person, used the way my examples use them. "
        + "Never Arabic script, never other Arabic dialects, never a Lebanese sentence I wouldn't write. "
        + "Most of my messages have none: only add one where my examples in a similar moment do. When unsure, English."

    private static let spanish = Set("que de y la el en es lo me te por pero si ya q bien vale tu mi muy como para estas tengo quieres ven donde".split(separator: " ").map(String.init))
    private static let english = Set("the and you i to is it that for of in my so but just u ur lol yeah what are have do not was im".split(separator: " ").map(String.init))
    private static let lebanese = Set("""
        kifak kifik kifkon shu chu chou shou habibi habibti hbb hb hbibi yalla yala ana inta enta inte inti 3am
        bas kteer ktir mni7 mnih mne7 hayde hayda hek heik wlek wallah walla tayeb tab inshallah inchallah ya3ne yaane yane
        ba3d ba3den lyom bukra mbere7 hala2 halla2 hon honik leh lesh kif mish msh mesh la2 akid tamam ahla ahlan marhaba
        sahtein sa7tein yislamo habibe 2albe albe tfaddal bshu baddak badde baddi baddna nroo7 roo7 fi mafi khalas khalass
        shi chi shway shwayye ktiir ma3 ma3ak ma3ik 3ala 3a 3an w2t wa2t sar sa7 sah hayk yi yii ya3tik ya3tiki tislam
        tislamele mabrouk mabrook tekram yaa3ni ma32oul ma32ul kello kell nshalla nshallah bi7ebak bhebak
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let numberLetters = try! NSRegularExpression(pattern: "^([a-z]*[23578][a-z]+[a-z0-9]*|[a-z]+[23578][a-z]*)$")
    private static let notLebanese = try! NSRegularExpression(
        pattern: "^(\\d+(am|pm|st|nd|rd|th|h|k|m|min|mins|x|s|gb|mb|kg|km|cm)|\\d+|str8|gr8|l8r?|m8|w8|h8|2day|2moro|2nite|2night|b4|4ever|2gether)$")
    private static let latinWord = try! NSRegularExpression(pattern: "[A-Za-z0-9']+")
    private static let langWord = try! NSRegularExpression(pattern: "[a-z0-9áéíóúñ]+")

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> [String] {
        regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    private static func whole(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Lebanese written in Latin letters: known words, or letters mixed with 2, 3, 5, 7, 8 (3 = ع, 7 = ح…).
    static func isLebanese(_ word: String) -> Bool {
        let w = word.lowercased()
        if lebanese.contains(w) { return true }
        return whole(numberLetters, w) && !whole(notLebanese, w) && w.filter(\.isLetter).count >= 2
    }

    static func hasArabicScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) }
    }

    static func hasEmoji(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x1F300...0x1FAFF).contains($0.value) || (0x2600...0x27BF).contains($0.value) }
    }

    /// english, spanish, lebanese, arabic, or other when it can't tell.
    static func language(_ text: String) -> String {
        if hasArabicScript(text) { return "arabic" }
        let w = matches(langWord, text.lowercased())
        let scores: [(String, Double)] = [("spanish", Double(w.filter(spanish.contains).count)),
                                          ("english", Double(w.filter(english.contains).count)),
                                          ("lebanese", 1.5 * Double(w.filter(isLebanese).count))]
        let best = scores.reduce(scores[0]) { $1.1 > $0.1 ? $1 : $0 }
        return best.1 > 0 ? best.0 : "other"
    }

    /// How far a draft is from how I text this person. Lower is more me.
    static func offStyle(_ draft: String, _ habit: Habit) -> Double {
        let lines = draft.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let msgs = lines.isEmpty ? [""] : lines
        let words = Double(msgs.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }) / Double(msgs.count)
        var cost = abs(Double(msgs.count) - habit.count) * 0.6
        cost += abs(log((words + 1) / (habit.words + 1))) * 1.5
        let starts = msgs.compactMap(\.first).filter(\.isLetter)
        if !starts.isEmpty {
            cost += abs(Double(starts.filter(\.isLowercase).count) / Double(starts.count) - habit.lower)
        }
        cost += abs((msgs.contains(where: hasEmoji) ? 1 : 0) - min(1, habit.emoji * 1.5)) * 0.5
        if hasArabicScript(draft) { cost += 3 }
        let mine = Set(habit.leb)
        cost += 1.2 * Double(matches(latinWord, draft).filter { isLebanese($0) && !mine.contains($0.lowercased()) }.count)
        let lang = language(draft)
        if lang != "other" { cost += 1.2 * (1 - (habit.langs[lang] ?? 0)) }
        return cost
    }

    /// Placeholders like [photo] stand for media in my history; never send them as text.
    static func tidy(_ text: String) -> String {
        let placeholder = try! NSRegularExpression(
            pattern: #"\[(photo|video|voice note|sticker|gif|document|contact|video note|file)\]"#, options: .caseInsensitive)
        let speaker = try! NSRegularExpression(pattern: #"^(?:me:\s*)+"#, options: .caseInsensitive)
        return text.split(whereSeparator: \.isNewline).map { raw -> String in
            let text = String(raw)
            let line = placeholder.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
                .trimmingCharacters(in: .whitespaces)
            return speaker.stringByReplacingMatches(in: line, range: NSRange(line.startIndex..., in: line), withTemplate: "")
                .trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty && $0 != "```" }.joined(separator: "\n")
    }
}
