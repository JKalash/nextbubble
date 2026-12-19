import Foundation

/// Deterministic and offline. Correct explicit slips and a single unambiguous
/// key error in a familiar chat word. Leave uncertain guesses to the user.
struct TypingCorrection {
    static let preferenceKey = "correctCommonTypos"

    // Short, multi-error and otherwise ambiguous spellings need individual review.
    private static let english = [
        "teh": "the", "hte": "the", "tge": "the", "tje": "the", "thw": "the",
        "thier": "their", "taht": "that", "thta": "that", "tihs": "this", "htis": "this",
        "thsi": "this", "thsoe": "those", "hwo": "how", "whne": "when", "waht": "what",
        "whta": "what", "whst": "what", "wherre": "where", "wich": "which",
        "coudl": "could", "shoudl": "should", "woudl": "would", "shold": "should", "woud": "would",
        "becuase": "because", "beacuse": "because", "becouse": "because", "becaus": "because",
        "alwyas": "always", "wiht": "with",
        "yuo": "you", "yuor": "your", "yrou": "your",
        "thansk": "thanks", "tahnks": "thanks", "thnaks": "thanks", "thaks": "thanks",
        "plase": "please", "pleaes": "please", "peopel": "people", "htey": "they",
        "tommorow": "tomorrow", "tommorrow": "tomorrow", "tomorow": "tomorrow",
        "tonihgt": "tonight", "rigth": "right", "soem": "some", "tiem": "time",
        "beleive": "believe", "recieve": "receive", "mesage": "message", "meesage": "message",
        "jsut": "just", "juat": "just", "cna": "can", "cxan": "can",
        "wnat": "want", "wamt": "want", "hvae": "have", "ahve": "have", "havw": "have",
        "liek": "like", "lieke": "like", "knoe": "know", "knwo": "know",
        "sory": "sorry", "lvoe": "love", "loev": "love", "thikn": "think", "thibk": "think", "helo": "hello", "cofee": "coffee",
        "goign": "going", "goinh": "going", "wrok": "work",
        "definately": "definitely", "definetely": "definitely", "seperate": "separate",
        "beter": "better", "agian": "again", "tomorroe": "tomorrow",
    ]
    private static let spanish = [
        "qeu": "que", "qie": "que", "qur": "que", "uqe": "que", "hloa": "hola", "hpla": "hola",
        "poruqe": "porque", "prque": "porque", "puedp": "puedo", "pueds": "puedes",
        "peudo": "puedo", "estiy": "estoy", "etsoy": "estoy",
        "graicas": "gracias", "gracais": "gracias", "grasias": "gracias", "gracis": "gracias",
        "muhcas": "muchas", "tmbien": "también", "ahroa": "ahora", "simepre": "siempre",
        "vamso": "vamos", "dodne": "donde",
    ]

    // A bilingual English profile historically accepted common Spanish slips.
    // Keep these curated pairs but never guess an unfamiliar language by distance.
    static let replacements = english.merging(spanish) { english, _ in english }
    private static let transpositions: [ChatLanguage: [String: String]] = [
        .fr: ["bonjoru": "bonjour", "meric": "merci", "dmeain": "demain", "toujorus": "toujours"],
        .it: ["garzie": "grazie", "domnai": "domani", "buongirono": "buongiorno", "stasear": "stasera"],
        .pt: ["obrigdao": "obrigado", "obrigdaa": "obrigada", "amanãh": "amanhã", "deposi": "depois"],
        .de: ["dnake": "danke", "morgne": "morgen", "vielliecht": "vielleicht", "glecih": "gleich"]
    ]

    // Keep casual unaccented spellings unaccented. Never infer a different
    // word from an existing dictionary entry or a common near neighbour.
    private static let englishWords = Set("""
        about above actually address after afternoon again agreed almost already always amazing
        another answer anything anywhere apartment appointment apologise around arrive arrived attention
        available awesome basically beautiful because before behaviour believe better birthday breakfast bring
        building busy calling cancelled catalogue centre change changed charger check checking cheers cheque choose coffee colour colours comfortable coming
        completely complicated concert confirm congratulations conversation correct could course
        defence definitely dialogue different difficult dinner doing download drinks driving earlier early either
        english enough evening eventually every everyone everything exactly excited exercise family
        favour favorite favourite feature feeling finally finish finished first flavour flight forget forgot forward
        found friday friend friends getting going great grey happen happy hello helps honestly honour house humour
        important instead interested interesting invite keyboard language later leave leaving library licence
        little living location longer looking lovely lunch mate maybe meeting message messages minute
        minutes missed missing misspelled misspelling mistake mobile moment momento monday money
        morning moving mum neighbour neighbours never night nothing number obviously offence office organise organised originally other outside people
        phone picture pictures place plans please possible practise probably problem programme question ready really
        realise realised reason receive recognise remember remembered reply restaurant right running saturday schedule school
        second separate shopping should someone something sometimes sorry sounds spanish station
        staying still straight sunday talking thank thanks theatre their there these thing things think
        thinking thirsty those through thursday today together tomorrow tonight travelled travelling trying tuesday tyre
        understand until waiting wanted weather wednesday weekend welcome whatever where which without
        wondering working world worried would writing yesterday
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let spanishWords = Set("""
        acuerdo ahora alguien amiga amigo amigos antes aqui avisa ayuda ayudar bastante bien buenas
        buenos calle cambio cerca claro comer comida comprar conmigo contigo cosas cuando cuanto
        cuenta decir dejar despues después dinero donde dormir empezar encanta encontrar entiendo
        entonces escuela esperando esperar estamos estar estoy genial gracias hablamos hablar hacer
        haciendo hasta hermana hermano juntos llamar llegar llevar luego lunes mañana mejor mensaje
        mensajes minutos muchas mucho necesitan necesito noche nosotros novio nueva nunca parece
        perfecto persona podemos porque problema pronto puedes puedo quedamos quedar quieres quiero
        rato responder restaurante saber salir seguro semana siempre siento siguiente sobre sábado
        también tarde tardes teléfono tenemos tengo terminado tiempo tiene tienes todavía trabajar
        trabajo vamos verdad viaje viernes volver vuelta
        """.split(whereSeparator: \.isWhitespace).map(String.init))

    private static let protected = Set("""
        aboard abroad agora alert alors alter amiga angel angle anther asiento atter being bonjour bought
        brought caliente calking charer charter cielo coker coking comme compear coner conform convert
        cossas coulda cuando cuanto cuentan cuentas cuento decir demain dentro diner dinero diving dulce
        dunner dunno encore ferling fiend form francesa from froward genual gonna gotta gracia gracias grupo gusto habibi habibti hacia haply haver hoise honesty imma incite juego justo kinda
        lager latter layer leaving lemme linch linda lindo linger living llega llegan llegar lively looming loving
        luego lynch mejor menor merci mieux minuet miswed mossed mujer nates neger niche novia novio nueva
        perros poner provably quedas querer quiet quite reponder responser restaurate salut saver saying
        shipping shoulda siento sober sopping staging sunray stared staring started starting taking tanto tarde
        tarse temps their there thirty thong though thought three through tienes tired toady toujours trade
        trail trial tried trough tying veery wanna wether whats worming woulda yalla
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    private static let englishByLength = Dictionary(grouping: englishWords.map(Array.init), by: \.count)
    private static let spanishByLength = Dictionary(grouping: spanishWords.map(Array.init), by: \.count)
    private static let nearby: [Character: String] = [
        "q":"wa", "w":"qeas", "e":"wrsd", "r":"etdf", "t":"ryfg", "y":"tugh", "u":"yihj",
        "i":"uojk", "o":"ipkl", "p":"ol", "a":"qwsz", "s":"awedzx", "d":"serfxc", "f":"drtgcv",
        "g":"ftyhvb", "h":"gyujbn", "j":"huiknm", "k":"jiolm", "l":"kop", "z":"asx", "x":"zsdc",
        "c":"xdfv", "v":"cfgb", "b":"vghn", "n":"bhjm", "m":"njk"
    ]

    /// Reject competing targets. Adjacent substitutions and dropped letters
    /// are limited to the inside of longer words to spare names and endings.
    static func correction(for word: String, language: ChatLanguage) -> String? {
        guard language == .en || language == .es else { return transpositions[language]?[word] }
        if let match = (language == .es ? spanish : replacements)[word] { return match }
        guard !englishWords.contains(word), !spanishWords.contains(word), !protected.contains(word) else { return nil }
        let byLength = language == .es ? spanishByLength : englishByLength
        let typed = Array(word)
        let n = typed.count
        guard n >= 5, n <= 18, typed[n-1] != typed[n-2] else { return nil }
        for i in 2..<n where typed[i] == typed[i-1] && typed[i] == typed[i-2] { return nil }
        var best: String?
        for length in (n-1)...(n+1) {
            for target in byLength[length] ?? [] {
                var i = 0
                while i < min(n, length), typed[i] == target[i] { i += 1 }
                guard i < min(n, length) else { continue }
                if length == n {
                    guard i + 1 < n else { continue }
                    let swapped = typed[i] == target[i+1] && typed[i+1] == target[i]
                    if swapped {
                        guard typed[(i+2)...].elementsEqual(target[(i+2)...]) else { continue }
                    } else {
                        guard i > 0, nearby[target[i]]?.contains(typed[i]) == true,
                              typed[(i+1)...].elementsEqual(target[(i+1)...]) else { continue }
                    }
                } else if length == n - 1 {
                    guard i > 0, typed[i] == typed[i-1], !"aeiou".contains(typed[i]),
                          typed[(i+1)...].elementsEqual(target[i...]) else { continue }
                } else {
                    guard length >= 7, i > 0, typed[i...].elementsEqual(target[(i+1)...]) else { continue }
                }
                if best != nil { return nil }
                best = String(target)
            }
        }
        return best
    }

    struct Change {
        let remove: String
        let insert: String

        // Accept the exact edit or a matching sliding window. A host may
        // replace the draft inside insertText without changing document IDs.
        func matches(_ result: DraftExcerpt, from previous: DraftExcerpt) -> Bool {
            let before = previous.before ?? ""
            guard previous.document == result.document, !result.hasSelection,
                  (previous.after ?? "") == (result.after ?? ""), before.hasSuffix(remove) else { return false }
            let expected = String(before.dropLast(remove.count)) + insert
            let observed = result.before ?? ""
            if observed == expected { return true }
            let growth = insert.count - remove.count - (previous.selected?.count ?? 0)
            return ExpectedText(expected, growth: growth).matches(observed)
        }
    }

    /// A fixed-size excerpt can drop a prefix on insertion or reveal one
    /// on deletion. Match all overlapping characters and allow exactly the
    /// displacement caused by our edit. Never match just a word.
    private struct ExpectedText {
        let full: Int
        let shifted: Int?
        let revealed: Int

        init(_ text: String, growth: Int) {
            full = text.hashValue
            // Require enough preceding context even for an 18-letter word.
            let common = text.dropFirst(max(0,growth))
            let canSlide = common.prefix(32).count == 32
            shifted = canSlide && growth > 0 ? common.hashValue : nil
            revealed = canSlide ? max(0,-growth) : 0
        }

        func matches(_ text: String) -> Bool {
            let hash = text.hashValue
            return hash == full || hash == shifted || (revealed > 0 && text.dropFirst(revealed).hashValue == full)
        }
    }

    private struct Receipt {
        let document: UUID
        let expected: ExpectedText
        let undo: Change
    }

    /// Keep a count and a process-local fingerprint, never a buffer of typed text.
    private struct Word {
        let document: UUID
        let count: Int
        let expected: ExpectedText
    }
    private var receipt: Receipt?
    private var word: Word?

    /// Keep a host edit from becoming eligible again just because its text
    /// later looks identical to the last word or correction.
    mutating func observe(_ draft: DraftExcerpt?) {
        guard let expected = word?.expected ?? receipt?.expected else { return }
        guard let draft, draft.document == (word?.document ?? receipt?.document),
              !draft.hasSelection, (draft.after ?? "").isEmpty,
              let before = draft.before, expected.matches(before) else {
            self = Self()
            return
        }
    }

    /// Only finish a word typed here, at the end of the same unselected draft.
    /// A period might start a domain, so wait for the following space.
    mutating func key(_ key: String, at draft: DraftExcerpt?, language: ChatLanguage = .en,
                      lookup: ((String) -> String?)? = nil) -> Change? {
        receipt = nil
        let previous = word
        word = nil
        guard let draft, !draft.hasSelection, (draft.after ?? "").isEmpty, key.count == 1 else { return nil }
        let before = draft.before ?? ""
        let count = previous.flatMap {
            $0.document == draft.document && $0.expected.matches(before) ? $0.count : nil
        } ?? 0
        if count == 0, let last = before.last, !last.isWhitespace, !"¿¡(".contains(last) { return nil }
        if " ,!?;:…".contains(key) {
            guard count > 0 else { return nil }
            let period = before.hasSuffix(".")
            guard !period || key == " " else { return nil }
            let original = String(before.suffix(count))
            let spelling = period ? String(original.dropLast()) : original
            let lowered = spelling.lowercased()
            let titleCase = spelling.first?.isUppercase == true && spelling.dropFirst() == lowered.dropFirst()
            // Leave ALL-CAPS acronyms and mixed-case names alone.
            guard spelling == lowered || titleCase else { return nil }
            var candidate = spelling == lowered ? Self.correction(for: lowered, language: language) : nil
            if candidate == nil, let lookup, spelling.count >= 3,
               !Self.protected.contains(lowered),
               !Self.englishWords.contains(lowered),
               !Self.spanishWords.contains(lowered),
               let guess = lookup(spelling),
               guess.lowercased() != lowered {
                candidate = guess
            }
            guard var corrected = candidate else { return nil }
            if titleCase, let first = corrected.first, first.isLowercase {
                corrected = first.uppercased() + corrected.dropFirst()
            }
            return replacement(for: original, with: corrected + (period ? "." : ""), separator: key,
                               before: before, document: draft.document)
        }
        let lowerKey = key.lowercased()
        guard count < 18, !before.hasSuffix("."),
              "abcdefghijklmnopqrstuvwxyzáàâäãåæçéèêëíìîïñóòôöõøœúùûüßÿ".contains(lowerKey) || (count > 0 && key == ".") else { return nil }
        word = Word(document: draft.document, count: count + 1, expected: ExpectedText(before + key, growth:1))
        return nil
    }

    /// An explicit suggestion may change case or add an accent. Revalidate
    /// the complete visible word before modifying even one character.
    mutating func accept(_ suggestion: String, replacing word: String, at draft: DraftExcerpt) -> Change? {
        self = Self()
        guard !draft.hasSelection, (draft.after ?? "").isEmpty,
              let before = draft.before, !word.isEmpty, before.hasSuffix(word),
              word.contains(where: \.isLetter), word.allSatisfy({ $0.isLetter || $0.isNumber || "'’-".contains($0) }),
              !suggestion.isEmpty, suggestion.count <= 80,
              suggestion == suggestion.trimmingCharacters(in: .whitespacesAndNewlines),
              !suggestion.contains(where: \.isNewline) else { return nil }
        if let last = before.dropLast(word.count).last, !last.isWhitespace, !"¿¡(".contains(last) { return nil }
        return replacement(for: word, with: suggestion, separator: " ", before: before, document: draft.document)
    }

    private mutating func replacement(for original: String, with corrected: String, separator: String,
                                      before: String, document: UUID) -> Change {
        let common = zip(original, corrected).prefix { $0 == $1 }.count
        let remove = String(original.dropFirst(common))
        let insert = String(corrected.dropFirst(common)) + separator
        if original != corrected {
            let expected = String(before.dropLast(remove.count)) + insert
            receipt = Receipt(document: document, expected: ExpectedText(expected, growth: insert.count - remove.count),
                              undo: Change(remove: insert, insert: remove))
        }
        return Change(remove: remove, insert: insert)
    }

    /// Immediate Backspace restores the original spelling, without the triggering separator.
    /// Hitting the separator again accepts that original spelling.
    mutating func backspace(at draft: DraftExcerpt?) -> Change? {
        let previous = word
        let lastCorrection = receipt
        self = Self()
        guard let draft, !draft.hasSelection, (draft.after ?? "").isEmpty,
              let before = draft.before else { return nil }
        if let lastCorrection, lastCorrection.document == draft.document,
           lastCorrection.expected.matches(before), before.hasSuffix(lastCorrection.undo.remove) {
            return lastCorrection.undo
        }
        // Deleting an extra letter keeps the rest of this locally typed
        // word eligible. The next key must verify the host made that edit.
        if let previous, previous.document == draft.document, previous.count > 1,
           previous.expected.matches(before) {
            word = Word(document:draft.document, count:previous.count - 1,
                        expected:ExpectedText(String(before.dropLast()),growth:-1))
        }
        return nil
    }
}

struct ShiftState {
    enum Mode { case off, once, locked }
    private(set) var mode: Mode = .off
    private var lastTap: ContinuousClock.Instant?

    mutating func tap(at now: ContinuousClock.Instant = .now) {
        if mode == .once, let lastTap, now - lastTap < .milliseconds(350) {
            mode = .locked
        } else {
            mode = mode == .off ? .once : .off
        }
        lastTap = mode == .once ? now : nil
    }

    mutating func toggleCapsLock() {
        mode = mode == .locked ? .off : .locked
        lastTap = nil
    }

    mutating func consumed() {
        if mode == .once { self = .init() }
    }
}

struct KeyVariants {
    private static let alternatives: [String: String] = [
        "a": "áàâäãåæ", "c": "çćč", "e": "éèêë", "i": "íìîï", "n": "ñń",
        "o": "óòôöõøœ", "u": "úùûü", "s": "ßśš", "y": "ýÿ", "z": "žźż",
        "?": "¿", "!": "¡", ".": "…", "0": "°", "-": "–—", "'": "’‘",
        "\"": "“”«»", "$": "£€¥¢", "£": "$€¥¢", "€": "$£¥¢", "&": "§"
    ]

    let choices: [String]
    let opensLeft: Bool

    init(base: String, uppercase: Bool, opensLeft: Bool) {
        self.opensLeft = opensLeft
        let letters = Self.alternatives[base] ?? ""
        let plain = uppercase ? base.uppercased() : base
        choices = letters.isEmpty ? [] : [plain] + letters.map { uppercase ? ($0 == "ß" ? "ẞ" : $0.uppercased()) : String($0) }
    }

    /// Holding still always keeps the original letter, including after the picker opens.
    func index(drag: CGFloat, step: CGFloat) -> Int {
        let distance = opensLeft ? -drag : drag
        return min(choices.count - 1, max(0, Int((distance / step).rounded())))
    }
}

/// Instant, offline multilingual word-to-emoji suggestions for the keyboard top bar.
/// Shown as optional tap-to-replace chips — never auto-inserted on Space.
enum EmojiSuggestions {
    private static let entries: [(String, [String])] = [
        // Reactions & emotions
        ("lol", ["😂", "🤣"]), ("lmao", ["😂", "💀"]), ("lmaoo", ["😂", "💀"]),
        ("haha", ["😂", "😄"]), ("hahaha", ["😂", "🤣"]), ("jaja", ["😂", "🤣"]), ("jajaja", ["😂", "🤣"]),
        ("laugh", ["😂", "🤣"]), ("laughing", ["😂", "🤣"]), ("funny", ["😂", "🤣"]), ("hilarious", ["🤣", "😂"]),
        ("cry", ["😭", "😢"]), ("crying", ["😭", "😢"]), ("sad", ["😢", "😔"]), ("triste", ["😢", "😔"]),
        ("love", ["❤️", "🥰"]), ("amor", ["❤️", "🥰"]), ("amour", ["❤️", "🥰"]), ("liebe", ["❤️", "🥰"]),
        ("heart", ["❤️", "🫶"]), ("hearts", ["❤️", "💕"]), ("corazon", ["❤️", "🫶"]), ("coeur", ["❤️", "🫶"]),
        ("smile", ["😊", "😄"]), ("happy", ["😊", "😄"]), ("feliz", ["😊", "🥳"]), ("content", ["😊"]),
        ("wink", ["😉"]), ("kiss", ["😘", "💋"]), ("beso", ["😘", "💋"]), ("besos", ["😘", "💋"]), ("bisou", ["😘"]),
        ("hug", ["🤗"]), ("hugs", ["🤗"]), ("abrazo", ["🤗"]), ("abrazos", ["🤗"]),
        ("blush", ["😳", "😊"]), ("shy", ["😳", "🥺"]), ("cute", ["🥹", "🥰"]), ("adorable", ["🥹", "🥰"]),
        ("cool", ["😎"]), ("chill", ["😎", "😌"]), ("genial", ["😎", "🙌"]),
        ("fire", ["🔥"]), ("lit", ["🔥"]), ("fuego", ["🔥"]), ("feu", ["🔥"]), ("hot", ["🔥", "🥵"]),
        ("dead", ["💀"]), ("skull", ["💀"]), ("rip", ["💀"]), ("dying", ["💀", "😂"]),
        ("omg", ["😱", "😳"]), ("shock", ["😱", "😮"]), ("shocked", ["😱", "😳"]), ("whoa", ["😮", "🤯"]),
        ("wow", ["😮", "🤯"]), ("mindblown", ["🤯"]), ("crazy", ["🤯", "🤪"]), ("loco", ["🤪", "🤯"]),
        ("angry", ["😡", "😤"]), ("mad", ["😤", "😡"]), ("annoyed", ["🙄", "😤"]), ("enfadado", ["😤", "😡"]),
        ("tired", ["😴", "🥱"]), ("sleep", ["😴", "💤"]), ("sleepy", ["🥱", "😴"]), ("cansado", ["😴", "🥱"]), ("sueno", ["😴", "🥱"]),
        ("sick", ["🤒", "🤧"]), ("ill", ["🤒", "😷"]), ("enfermo", ["🤒", "🤧"]),
        ("nervous", ["😅", "😬"]), ("awkward", ["😬", "😅"]), ("oops", ["😅", "🫣"]), ("phew", ["😮‍💨", "😅"]),
        ("think", ["🤔"]), ("thinking", ["🤔"]), ("hmm", ["🤔"]), ("wonder", ["🤔"]),
        ("shrug", ["🤷"]), ("idk", ["🤷"]), ("dunno", ["🤷"]),
        ("eye", ["👀"]), ("eyes", ["👀"]), ("look", ["👀"]), ("looking", ["👀"]), ("watch", ["👀"]),
        ("smirk", ["😏"]), ("cheeky", ["😏", "😜"]), ("silly", ["🤪", "😜"]),
        ("proud", ["🥹", "👏"]), ("grateful", ["🥹", "🙏"]), ("blessed", ["🥹", "🙏"]), ("sweet", ["🥹", "🥰"]),
        ("sorry", ["🙏", "😅"]), ("perdon", ["🙏", "😅"]), ("desole", ["🙏", "😅"]),
        ("please", ["🙏", "🥺"]), ("pls", ["🙏", "🥺"]), ("plz", ["🙏", "🥺"]), ("porfa", ["🙏", "🥺"]),
        ("thanks", ["🙏", "🫶"]), ("thank", ["🙏", "🫶"]), ("thx", ["🙏"]), ("ty", ["🙏"]),
        ("gracias", ["🙏", "🫶"]), ("merci", ["🙏", "🫶"]), ("danke", ["🙏"]), ("grazie", ["🙏"]), ("obrigado", ["🙏"]), ("obrigada", ["🙏"]),
        ("scared", ["😨", "😱"]), ("nervous", ["😅", "😬"]), ("excited", ["🤩", "🥳"]), ("emocionado", ["🤩", "🥳"]),
        ("bored", ["🥱", "😑"]), ("aburrido", ["🥱", "😑"]), ("confused", ["😕", "🤔"]),
        // Hands & gestures
        ("ok", ["👌", "👍"]), ("okay", ["👌", "👍"]), ("vale", ["👌", "👍"]), ("perfect", ["👌", "💯"]), ("perfecto", ["👌", "💯"]),
        ("yes", ["👍", "✅"]), ("yeah", ["👍", "🙌"]), ("yep", ["👍"]), ("si", ["👍", "✅"]), ("oui", ["👍"]),
        ("no", ["🙅", "❌"]), ("nope", ["🙅"]), ("stop", ["🛑", "✋"]),
        ("good", ["👍", "😊"]), ("nice", ["👍", "🙌"]), ("great", ["🙌", "👍"]), ("awesome", ["🤩", "🔥"]), ("bien", ["👍", "😊"]), ("bueno", ["👍"]),
        ("clap", ["👏"]), ("bravo", ["👏"]), ("congrats", ["🎉", "👏"]), ("congratulations", ["🎉", "👏"]), ("felicidades", ["🎉", "🥳"]),
        ("hi", ["👋"]), ("hey", ["👋"]), ("hello", ["👋"]), ("hola", ["👋"]), ("salut", ["👋"]), ("ciao", ["👋"]),
        ("bye", ["👋"]), ("adios", ["👋"]), ("chao", ["👋"]), ("wave", ["👋"]),
        ("pray", ["🙏"]), ("hope", ["🤞", "🙏"]), ("ojala", ["🤞", "🙏"]), ("luck", ["🍀", "🤞"]), ("suerte", ["🍀", "🤞"]),
        ("peace", ["✌️"]), ("muscle", ["💪"]), ("gym", ["💪", "🏋️"]), ("workout", ["💪", "🏋️"]), ("strong", ["💪"]), ("entrenar", ["💪"]),
        ("deal", ["🤝"]), ("agreed", ["🤝", "👍"]), ("salute", ["🫡"]), ("respect", ["🫡", "🙌"]),
        ("cheers", ["🥂", "🍻"]), ("salud", ["🥂", "🍻"]), ("sante", ["🥂", "🍻"]), ("prost", ["🍻"]),
        // Food & drink
        ("coffee", ["☕️"]), ("cafe", ["☕️"]), ("espresso", ["☕️"]), ("latte", ["☕️"]), ("matcha", ["🍵"]), ("tea", ["🍵"]),
        ("beer", ["🍺", "🍻"]), ("cerveza", ["🍺", "🍻"]), ("biere", ["🍺"]), ("bier", ["🍺"]),
        ("wine", ["🍷"]), ("vino", ["🍷"]), ("vin", ["🍷"]), ("champagne", ["🥂"]),
        ("cocktail", ["🍸"]), ("drink", ["🍹", "🍻"]), ("drinks", ["🍻", "🍸"]), ("copas", ["🍸", "🍻"]),
        ("water", ["💧"]), ("agua", ["💧"]),
        ("pizza", ["🍕"]), ("burger", ["🍔"]), ("taco", ["🌮"]), ("tacos", ["🌮"]), ("sushi", ["🍣"]), ("pasta", ["🍝"]),
        ("cake", ["🎂", "🍰"]), ("tarta", ["🎂", "🍰"]), ("pastel", ["🎂"]), ("birthday", ["🎂", "🥳"]), ("cumple", ["🎂", "🥳"]), ("cumpleanos", ["🎂", "🥳"]),
        ("chocolate", ["🍫"]), ("cookie", ["🍪"]), ("cookies", ["🍪"]), ("avocado", ["🥑"]), ("salad", ["🥗"]),
        ("breakfast", ["🥐", "🍳"]), ("desayuno", ["🥐", "☕️"]), ("lunch", ["🍽️", "🥗"]), ("dinner", ["🍽️", "🍷"]), ("cena", ["🍽️", "🍷"]),
        ("food", ["🍽️", "😋"]), ("comida", ["🍽️", "😋"]), ("hungry", ["😋", "🍽️"]), ("hambre", ["😋", "🍽️"]), ("eat", ["🍽️", "😋"]), ("yummy", ["😋"]),
        // Travel, places, weather & time
        ("plane", ["✈️"]), ("flight", ["✈️"]), ("fly", ["✈️"]), ("vuelo", ["✈️"]), ("airport", ["✈️"]), ("aeropuerto", ["✈️"]), ("travel", ["✈️", "🌍"]), ("trip", ["✈️", "🧳"]), ("viaje", ["✈️", "🧳"]),
        ("car", ["🚗"]), ("drive", ["🚗"]), ("driving", ["🚗"]), ("coche", ["🚗"]), ("carro", ["🚗"]), ("uber", ["🚗"]), ("taxi", ["🚕"]),
        ("train", ["🚆"]), ("metro", ["🚇"]), ("tren", ["🚆"]), ("bus", ["🚌"]), ("bike", ["🚲"]), ("bici", ["🚲"]),
        ("walk", ["🚶"]), ("walking", ["🚶"]), ("run", ["🏃"]), ("running", ["🏃"]),
        ("home", ["🏠"]), ("house", ["🏠"]), ("casa", ["🏠"]), ("hotel", ["🏨"]),
        ("work", ["💼", "💻"]), ("office", ["💼", "🏢"]), ("trabajo", ["💼", "💻"]), ("oficina", ["🏢", "💼"]),
        ("phone", ["📱", "📞"]), ("call", ["📞", "📱"]), ("llamar", ["📞"]), ("telefono", ["📱"]),
        ("beach", ["🏖️", "🌊"]), ("playa", ["🏖️", "🌊"]), ("sea", ["🌊"]), ("ocean", ["🌊"]), ("pool", ["🏊", "☀️"]),
        ("sun", ["☀️", "🌞"]), ("sunny", ["☀️", "😎"]), ("sol", ["☀️", "🌞"]), ("summer", ["☀️", "🏖️"]), ("verano", ["☀️", "🏖️"]), ("calor", ["🥵", "☀️"]),
        ("rain", ["🌧️", "☔️"]), ("raining", ["🌧️", "☔️"]), ("lluvia", ["🌧️", "☔️"]), ("lloviendo", ["🌧️", "☔️"]),
        ("snow", ["❄️", "☃️"]), ("nieve", ["❄️"]), ("cold", ["🥶", "❄️"]), ("frio", ["🥶", "❄️"]), ("winter", ["❄️"]),
        ("moon", ["🌙"]), ("night", ["🌙", "✨"]), ("noche", ["🌙", "✨"]), ("gn", ["🌙", "😴"]),
        ("morning", ["☀️", "🌅"]), ("gm", ["☀️", "☕️"]), ("manana", ["☀️", "📅"]),
        ("star", ["⭐️", "✨"]), ("stars", ["✨", "⭐️"]), ("sparkles", ["✨"]), ("magic", ["✨", "🪄"]),
        ("clock", ["⏰"]), ("time", ["⏰", "⏳"]), ("late", ["⏰", "😅"]), ("tarde", ["⏰"]), ("wait", ["⏳"]), ("waiting", ["⏳"]),
        ("calendar", ["📅"]), ("date", ["📅", "❤️"]), ("schedule", ["📅"]),
        ("location", ["📍"]), ("pin", ["📍"]), ("map", ["🗺️", "📍"]), ("world", ["🌍"]), ("mundo", ["🌍"]),
        // Celebrations, fun, sports & life
        ("party", ["🎉", "🥳"]), ("fiesta", ["🎉", "🥳"]), ("celebrate", ["🎉", "🥂"]),
        ("gift", ["🎁"]), ("present", ["🎁"]), ("regalo", ["🎁"]),
        ("music", ["🎵", "🎧"]), ("song", ["🎵", "🎶"]), ("musica", ["🎵", "🎧"]), ("cancion", ["🎵"]), ("concert", ["🎤", "🎶"]),
        ("movie", ["🎬", "🍿"]), ("film", ["🎬", "🍿"]), ("pelicula", ["🎬", "🍿"]), ("cine", ["🎬", "🍿"]), ("popcorn", ["🍿"]),
        ("game", ["🎮"]), ("gaming", ["🎮"]), ("play", ["🎮"]),
        ("football", ["⚽️"]), ("soccer", ["⚽️"]), ("futbol", ["⚽️"]), ("basketball", ["🏀"]), ("tennis", ["🎾"]), ("padel", ["🎾"]),
        ("win", ["🏆", "🎉"]), ("won", ["🏆", "🎉"]), ("winner", ["🏆", "🥇"]), ("trophy", ["🏆"]), ("ganar", ["🏆"]),
        ("money", ["💸", "💰"]), ("cash", ["💸", "💵"]), ("pay", ["💸", "💳"]), ("dinero", ["💸", "💰"]), ("rich", ["💰"]),
        ("shop", ["🛍️"]), ("shopping", ["🛍️"]), ("buy", ["🛍️"]), ("comprar", ["🛍️"]),
        ("book", ["📚"]), ("read", ["📖", "📚"]), ("reading", ["📖"]), ("libro", ["📚"]),
        ("camera", ["📸"]), ("photo", ["📸"]), ("pic", ["📸"]), ("foto", ["📸"]), ("selfie", ["🤳"]),
        ("dog", ["🐶"]), ("puppy", ["🐶"]), ("perro", ["🐶"]), ("cat", ["🐱"]), ("kitty", ["🐱"]), ("gato", ["🐱"]),
        ("flower", ["🌸", "💐"]), ("flowers", ["💐", "🌸"]), ("flores", ["💐", "🌹"]), ("rose", ["🌹"]), ("tree", ["🌿", "🌳"]),
        ("rocket", ["🚀"]), ("launch", ["🚀"]), ("ship", ["🚀"]), ("soon", ["🔜", "🚀"]),
        ("hundred", ["💯"]), ("facts", ["💯"]), ("real", ["💯"]), ("true", ["💯", "✅"]),
        ("check", ["✅"]), ("done", ["✅"]), ("listo", ["✅"]), ("warning", ["⚠️"]), ("careful", ["⚠️"]), ("cuidado", ["⚠️"]),
        ("idea", ["💡"]), ("tip", ["💡"]), ("lock", ["🔒"]), ("secret", ["🤫", "🔒"]), ("key", ["🔑"]),
        ("crown", ["👑"]), ("king", ["👑"]), ("queen", ["👑"]), ("diamond", ["💎"]), ("gem", ["💎"]),
        ("ghost", ["👻"]), ("alien", ["👽"]), ("robot", ["🤖"]), ("ai", ["🤖", "✨"]),
        ("poop", ["💩"]), ("shit", ["💩"]), ("mierda", ["💩"]), ("clown", ["🤡"]), ("goat", ["🐐"]),
    ]

    private static let map: [String: [String]] = {
        var result: [String: [String]] = [:]
        result.reserveCapacity(entries.count)
        for (word, emojis) in entries where result[word] == nil {
            result[word] = emojis
        }
        return result
    }()

    static func matches(for word: String) -> [String] {
        let folded = word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return map[folded] ?? []
    }

    static func isEmoji(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.properties.isEmoji && !$0.isASCII }
    }
}

/// Resolves regional spelling dictionaries (e.g. en_GB vs en_US, pt_PT vs pt_BR)
/// and the primary currency key (£ / € / $) from the device locale.
enum KeyboardLocale {
    private static let euroRegions: Set<String> = [
        "AT", "BE", "CY", "DE", "EE", "ES", "FI", "FR", "GR", "HR",
        "IE", "IT", "LT", "LU", "LV", "MT", "NL", "PT", "SI", "SK"
    ]

    static func primaryCurrency(preferredLanguages: [String] = Locale.preferredLanguages,
                                region: String? = Locale.current.region?.identifier,
                                currencySymbol: String? = Locale.current.currencySymbol) -> String {
        if currencySymbol == "£" { return "£" }
        if currencySymbol == "€" { return "€" }
        if let code = region?.uppercased() {
            if code == "GB" || code == "UK" { return "£" }
            if euroRegions.contains(code) { return "€" }
            return "$"
        }
        if let first = preferredLanguages.first {
            let parts = first.replacingOccurrences(of: "_", with: "-").split(separator: "-")
            if let last = parts.last?.uppercased(), parts.count >= 2 {
                if last == "GB" || last == "UK" { return "£" }
                if euroRegions.contains(last) { return "€" }
            }
        }
        return "$"
    }

    static func checkerLanguage(for language: ChatLanguage,
                                preferredLanguages: [String] = Locale.preferredLanguages,
                                region: String? = Locale.current.region?.identifier,
                                available: [String]) -> String? {
        let base = language.rawValue.lowercased()
        let lookup = Dictionary(available.map { ($0.replacingOccurrences(of: "-", with: "_").lowercased(), $0) },
                                uniquingKeysWith: { first, _ in first })
        for identifier in preferredLanguages {
            let parts = identifier.replacingOccurrences(of: "_", with: "-").split(separator: "-").map { $0.lowercased() }
            guard parts.first == base else { continue }
            // Match explicit language-region (e.g. en-GB -> en_GB, es-MX -> es_MX, pt-PT -> pt_PT).
            if let reg = parts.dropFirst().first(where: { $0.count == 2 && $0.allSatisfy(\.isLetter) }),
               let exact = lookup["\(base)_\(reg)"] {
                return exact
            }
        }
        if let region = region?.lowercased(), let exact = lookup["\(base)_\(region)"] {
            return exact
        }
        return available.first { $0.prefix(2).lowercased() == base }
    }
}

enum KeyPage {
    case letters, numbers, symbols

    /// Resume letters after starting a contraction or a Spanish question.
    /// Keep digits available for decimals, clock times and multi-digit input.
    func afterTyping(_ value: String) -> Self {
        switch value {
        case " ", "\n", "'", "’", "¿", "¡": return .letters
        default: return self
        }
    }

    var rows: [[String]] { rows(currency: "$") }

    func rows(currency: String) -> [[String]] {
        let lines: [String]
        switch self {
        case .letters: lines = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        case .numbers:
            let sym = (currency == "£" || currency == "€") ? currency : "$"
            lines = ["1234567890", "-/:;()\(sym)&@\"", ".,?!'"]
        case .symbols:
            let others: String
            switch currency {
            case "£": others = "€$¥"
            case "€": others = "$£¥"
            default: others = "€£¥"
            }
            lines = ["[]{}#%^*+=", "_\\|~<>\(others)•", ".,?!'"]
        }
        return lines.map { $0.map(String.init) }
    }
}

/// Press 123 and slide to a single digit or punctuation mark, then resume
/// typing letters. A drag must never activate Delete, Return or the globe.
enum NumberSlide: Equatable {
    case showNumbers, insert(String), cancel

    static func sideWidth(_ width: CGFloat) -> CGFloat { width * 0.15 }
    static func toggleWidth(_ width: CGFloat) -> CGFloat { min(96, width / 8) }
    static func returnWidth(_ width: CGFloat) -> CGFloat { min(130, width / 4) }

    static func destination(from start: CGPoint, to point: CGPoint, in size: CGSize, currency: String = "$") -> Self {
        let rows = KeyPage.numbers.rows(currency: currency)
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
              point.x >= 0, point.x < size.width, point.y >= 0, point.y < size.height else { return .cancel }
        let row = Int(point.y / size.height * 4)
        if row >= rows.count { return point.x < toggleWidth(size.width) ? .showNumbers : .cancel }
        // Keep a small amount of tap drift from selecting the nearby period.
        if abs(point.x - start.x) < 10, abs(point.y - start.y) < 10 { return .showNumbers }
        let inset = row == 2 ? sideWidth(size.width) : 0
        guard point.x >= inset, point.x < size.width - inset else { return .cancel }
        let keys = rows[row]
        let fraction = (point.x - inset) / (size.width - 2 * inset)
        return .insert(keys[min(keys.count - 1, Int(fraction * CGFloat(keys.count)))])
    }
}

#if canImport(UIKit)
import SwiftUI

enum KeyboardReturnAction: Equatable {
    case lineBreak
    case search(enabled: Bool)

    @MainActor static func forField(_ field: UITextDocumentProxy?) -> Self {
        guard let field, field.returnKeyType == .search || field.keyboardType == .webSearch else {
            return .lineBreak
        }
        return .search(enabled: field.enablesReturnKeyAutomatically != true || field.hasText)
    }
}

/// The demo and the extension share the same keys, gestures and reply picker.
/// Only the host knows how to edit its draft or switch to another keyboard.
struct TypingKeys<SwitchKey: View>: View {
    let compact: Bool
    let type: (String) -> Void
    let delete: () -> Void
    var offersCorrections = false
    var returnAction = KeyboardReturnAction.lineBreak
    @ViewBuilder let switchKey: SwitchKey
    @State private var presses = KeyPressOrder()
    @State private var spaceDown = false
    @Environment(\.isEnabled) private var enabled
    @State private var page = KeyPage.letters
    @State private var shift = ShiftState()
    @Namespace private var keyboardSpace
    @Environment(\.displayScale) private var scale
    @GestureState private var slide: NumberSlide?
    @AppStorage(TypingCorrection.preferenceKey) private var correctTypos = true

    private var visiblePage: KeyPage { slide == nil ? page : .numbers }
    private var primaryCurrency: String { KeyboardLocale.primaryCurrency() }

    var body: some View {
        GeometryReader { area in
            // Keep the 7 letters on the same staggered grid as the 9 above.
            // Z and M own the additional space beside Shift and Delete.
            let gutter = visiblePage == .letters ? area.size.width / 50 : 0
            let side = NumberSlide.sideWidth(area.size.width) - gutter
            // Share a fractional boundary just once. Independent rounding
            // otherwise puts a stray pixel beside the number key.
            let toggle = NumberSlide.toggleWidth(area.size.width)
            let snappedToggle = (toggle * scale).rounded(.up) / scale
            VStack(spacing: 0) {
                ForEach(Array(visiblePage.rows(currency: primaryCurrency).enumerated()), id: \.offset) { index, row in
                    HStack(spacing: 0) {
                        if index == 2 { modifierKey.frame(width: side) }
                        ForEach(Array(row.enumerated()), id: \.element) { column, base in
                            let uppercase = shift.mode != .off && visiblePage == .letters
                            let edge = column == 0 || column == row.count - 1
                            let margin = edge && visiblePage == .letters
                                ? (index == 1 ? area.size.width / 20 : index == 2 ? gutter : 0) : 0
                            CharacterKey(
                                title: uppercase ? base.uppercased() : base,
                                margin: margin, leadingEdge: column == 0,
                                firstRow: index == 0, outerKey: edge && index != 2,
                                variants: KeyVariants(base: base, uppercase: uppercase,
                                                      opensLeft: column * 2 >= row.count - 1),
                                compact: compact, sliding: slide == .insert(base), order: presses
                            ) { value in
                                // An overlapping key may still display the preceding one-shot Shift.
                                type(uppercase && shift.mode == .off ? value.lowercased() : value)
                                if page != .letters { page = page.afterTyping(value) }
                                shift.consumed()
                            }
                            .frame(width: visiblePage == .letters ? area.size.width / 10 + margin : nil)
                        }
                        if index == 2 {
                            deleteKey.frame(width: side)
                        }
                    }
                    .frame(height: area.size.height / 4)
                }
                HStack(spacing: 0) {
                    pageToggle(in: area.size)
                        .frame(width: snappedToggle)
                    switchKey
                    if offersCorrections {
                        space.contextMenu {
                            Toggle("Correct common typos", isOn: $correctTypos)
                        }
                        .accessibilityHint("Hold for typing settings")
                    } else { space }
                    returnKey.frame(width: NumberSlide.returnWidth(area.size.width))
                }
                .frame(height: area.size.height / 4)
            }
        }
        .onDisappear { presses.finish(cancelled: true) }
        .onChange(of: enabled) { _, available in
            if !available { presses.finish(cancelled: true) }
        }
        .coordinateSpace(name: keyboardSpace)
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder private func pageToggle(in size: CGSize) -> some View {
        if page == .letters {
            Text(slide == nil ? "123" : "ABC")
                .font(.system(size: compact ? 15 : 18))
                .offset(y: compact ? 0 : -1)
                .foregroundStyle(Style.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { KeyCap(fill: slide == nil ? Style.keyAlt : Style.accentWash, compact: compact, atLeftEdge: true) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(keyboardSpace))
                    .onChanged { _ in presses.finish() }
                    .updating($slide) { value, state, _ in
                        state = .destination(from: value.startLocation, to: value.location, in: size, currency: primaryCurrency)
                    }
                    .onEnded { value in
                        switch NumberSlide.destination(from: value.startLocation, to: value.location, in: size, currency: primaryCurrency) {
                        case .showNumbers: showNumbers()
                        case .insert(let text):
                            type(text)
                            shift.consumed()
                        case .cancel: break
                        }
                    })
                .sensoryFeedback(.selection, trigger: slide) { _, destination in
                    destination != nil && destination != .cancel
                }
                .onChange(of: slide != nil) { _, down in
                    if down { UIDevice.current.playInputClick() }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Numbers")
                .accessibilityHint("Show numbers, or slide to a single digit or symbol.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { showNumbers() }
        } else {
            actionKey("ABC", label: "Letters", atLeftEdge: true) {
                page = .letters
            }
        }
    }

    private var deleteKey: some View {
        DeleteKey(order: presses, action: delete, compact: compact)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { KeyCap(fill: Style.keyAlt, compact: compact) }
            .accessibilityHint("Hold to keep deleting")
    }

    private func showNumbers() {
        page = .numbers
        shift = .init()
    }

    @ViewBuilder private var returnKey: some View {
        // The host handles Return in its own field, including submitting a search.
        let perform = {
            type("\n")
            page = page.afterTyping("\n")
        }
        switch returnAction {
        case .lineBreak:
            actionKey("return", symbol: "return", action: perform)
        case .search(let enabled):
            actionKey("Search", symbol: "magnifyingglass", symbolOffset: -2, action: perform)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.6)
        }
    }

    private func insertSpace() {
        type(" ")
        page = page.afterTyping(" ")
    }

    private var space: some View {
        KeyCap(fill: spaceDown ? Style.pressedKey : Style.key, compact: compact, atLeftEdge: false)
            .overlay {
                KeyTouchSurface(order: presses, canHold: false, change: { drag, _ in
                    spaceDown = drag != nil
                }) { drag, _ in
                    if abs(drag.height) < 48 && abs(drag.width) < 90 { insertSpace() }
                }
            }
            .contentShape(Rectangle())
            .sensoryFeedback(.selection, trigger: spaceDown) { _, down in down }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("space")
            .accessibilityAddTraits(.isKeyboardKey)
            .accessibilityAction { presses.finish(); insertSpace() }
    }

    @ViewBuilder private var modifierKey: some View {
        if visiblePage == .letters {
            let symbol = shift.mode == .locked ? "capslock.fill" : (shift.mode == .once ? "shift.fill" : "shift")
            actionKey("Shift", symbol: symbol, atLeftEdge: true, fill: shift.mode == .off ? Style.keyAlt : Style.accentWash) {
                shift.tap()
            }
            .accessibilityValue(shift.mode == .locked ? String(localized: "Caps lock") : (shift.mode == .once ? String(localized: "On") : String(localized: "Off")))
            .accessibilityAction(named: "Toggle caps lock") {
                shift.toggleCapsLock()
            }
        } else {
            actionKey(visiblePage == .numbers ? "#+=" : "123", label: visiblePage == .numbers ? "Symbols" : "Numbers", atLeftEdge: true) {
                page = page == .numbers ? .symbols : .numbers
            }
        }
    }

    private func actionKey(_ title: String, label: String? = nil, symbol: String? = nil,
                           symbolOffset: CGFloat = 0, atLeftEdge: Bool = false,
                           fill: Color = Style.keyAlt, action: @escaping () -> Void) -> some View {
        Button {
            presses.finish()
            action()
        } label: {
            Group {
                if let symbol {
                    // Align the glyph within its face without moving its hit area.
                    Image(systemName: symbol).font(.system(size: 19))
                        .offset(y: compact ? 0 : symbolOffset)
                } else { Text(title).font(.system(size: 15)) }
            }
            .foregroundStyle(Style.ink)
            .lineLimit(1).minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { KeyCap(fill: fill, compact: compact, atLeftEdge: atLeftEdge) }
            .contentShape(Rectangle())
        }
        .buttonStyle(TypingKeyStyle())
        .accessibilityLabel(NSLocalizedString(label ?? title, comment: "Keyboard action"))
    }
}

/// Inset the key *face* only. The spaces between keys are still tap targets.
private struct KeyCap: View {
    let fill: Color
    let compact: Bool
    var atLeftEdge = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        RoundedRectangle(cornerRadius: compact ? 7 : 8).fill(fill)
            .shadow(color: Style.keyShadow.opacity(0.35), radius: 0, y: 1)
            .padding(.horizontal, compact ? 2.5 : 3)
            // The leading edge rounds inward by one physical pixel.
            .padding(.leading, atLeftEdge && !compact ? 1 / scale : 0)
            .padding(.top, compact ? 2.5 : 16.0 / 3)
            .padding(.bottom, compact ? 2.5 : 17.0 / 3)
            .allowsHitTesting(false)
    }
}

private struct TypingKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, down in down }
            .onChange(of: configuration.isPressed) { _, down in
                if down { UIDevice.current.playInputClick() }
            }
    }
}

/// Only the newest contact can still slide, choose an accent or cancel.
/// Each earlier key is settled on the next touch-down, even if its thumb
/// lifts last. The order belongs to one keyboard, never to the process.
@MainActor final class KeyPressOrder {
    struct Press {
        let id: ObjectIdentifier
        let change: (CGSize?, Bool) -> Void
        let commit: (CGSize, Bool) -> Void
        var distance = CGSize.zero
        var variants = false
    }

    private var current: Press?
    private var hold: Task<Void, Never>?

    func begin(_ id: ObjectIdentifier, canHold: Bool,
               change: @escaping (CGSize?, Bool) -> Void,
               commit: @escaping (CGSize, Bool) -> Void) {
        finish()
        current = Press(id: id, change: change, commit: commit)
        change(.zero, false)
        guard canHold else { return }
        hold = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard let self, self.current?.id == id else { return }
            self.current?.variants = true
            if let press = self.current { press.change(press.distance, true) }
        }
    }

    func move(_ id: ObjectIdentifier, _ distance: CGSize) {
        guard current?.id == id else { return }
        current?.distance = distance
        if let press = current { press.change(distance, press.variants) }
    }

    func end(_ id: ObjectIdentifier, _ distance: CGSize) {
        guard current?.id == id else { return }
        current?.distance = distance
        finish()
    }

    func cancel(_ id: ObjectIdentifier) {
        if current?.id == id { finish(cancelled: true) }
    }

    func finish(cancelled: Bool = false) {
        guard let press = current else { return }
        current = nil
        hold?.cancel()
        hold = nil
        press.change(nil, false)
        if !cancelled { press.commit(press.distance, press.variants) }
    }
}

/// A transparent multi-touch surface keeps each key's actual SwiftUI hit
/// rectangle, including the extra width of A and L. No second layout map.
private struct KeyTouchSurface: UIViewRepresentable {
    let order: KeyPressOrder
    let canHold: Bool
    let change: (CGSize?, Bool) -> Void
    let commit: (CGSize, Bool) -> Void
    @Environment(\.isEnabled) private var enabled

    init(order: KeyPressOrder, canHold: Bool, change: @escaping (CGSize?, Bool) -> Void,
         commit: @escaping (CGSize, Bool) -> Void) {
        self.order = order
        self.canHold = canHold
        self.change = change
        self.commit = commit
    }

    final class Pad: UIView {
        var surface: KeyTouchSurface?
        private var tracked: ObjectIdentifier?
        private var start = CGPoint.zero

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let surface else { return }
            for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
                let id = ObjectIdentifier(touch)
                tracked = id
                start = touch.location(in: nil)
                surface.order.begin(id, canHold: surface.canHold, change: surface.change, commit: surface.commit)
                UIDevice.current.playInputClick()
            }
        }

        private func drag(_ touch: UITouch) -> CGSize {
            let point = touch.location(in: nil)
            return CGSize(width: point.x - start.x, height: point.y - start.y)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches where ObjectIdentifier(touch) == tracked {
                surface?.order.move(ObjectIdentifier(touch), drag(touch))
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches where ObjectIdentifier(touch) == tracked {
                tracked = nil
                surface?.order.end(ObjectIdentifier(touch), drag(touch))
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            if touches.contains(where: { ObjectIdentifier($0) == tracked }) { cancelPress() }
        }

        func cancelPress() {
            if let tracked { surface?.order.cancel(tracked) }
            tracked = nil
        }
    }

    func makeUIView(context: Context) -> Pad {
        let view = Pad()
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ pad: Pad, context: Context) {
        pad.surface = self
        pad.isUserInteractionEnabled = enabled
    }

    static func dismantleUIView(_ pad: Pad, coordinator: ()) {
        pad.cancelPress()
        pad.surface = nil
    }
}

struct CharacterKey: View {
    let title: String
    let margin: CGFloat
    let leadingEdge: Bool
    let firstRow: Bool
    let outerKey: Bool
    let variants: KeyVariants
    let compact: Bool
    let sliding: Bool
    var order: KeyPressOrder
    let type: (String) -> Void
    @State private var press: CGSize?
    @State private var showingVariants = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { box in
            let step = max(1, min(42, box.size.width - margin))
            let open = showingVariants && !variants.choices.isEmpty
            let selected = open ? variants.index(drag: press?.width ?? 0, step: step) : 0
            let active = sliding || (press.map { accepts($0, size: box.size, open: open) } ?? false)
            Text(title)
                .font(.system(size: compact ? 19 : 25))
                .offset(y: compact || !title.allSatisfy(\.isLowercase) ? 0 : -7.0 / 3)
                .foregroundStyle(Style.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { KeyCap(fill: active ? Style.pressedKey : Style.key, compact: compact,
                                     atLeftEdge: outerKey && leadingEdge && margin == 0) }
                .padding(leadingEdge ? .leading : .trailing, margin)
                .contentShape(Rectangle())
                .overlay {
                    KeyTouchSurface(order: order, canHold: !variants.choices.isEmpty, change: { drag, open in
                        press = drag
                        showingVariants = open
                    }) { drag, open in
                        guard accepts(drag, size: box.size, open: open) else { return }
                        if open {
                            type(variants.choices[variants.index(drag: drag.width, step: step)])
                        } else { type(title) }
                    }
                }
                .overlay(alignment: .top) {
                    ZStack {
                        if active {
                            preview(open: open, selected: selected, step: step, width: box.size.width)
                                .transition(reduceMotion ? .identity : .scale(scale: 0.78, anchor: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(reduceMotion ? nil : (active ? .easeOut(duration: 0.065)
                        : .easeOut(duration: 0.06).delay(0.03)), value: active)
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                .sensoryFeedback(.selection, trigger: press != nil) { _, down in down }
                .sensoryFeedback(.selection, trigger: selected) { _, _ in active && open }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isKeyboardKey)
                .accessibilityAction { type(title) }
                .accessibilityActions {
                    ForEach(variants.choices.dropFirst(), id: \.self) { variant in
                        Button(variant) { type(variant) }
                    }
                }
        }
    }

    private func accepts(_ drag: CGSize, size: CGSize, open: Bool) -> Bool {
        guard drag.height < size.height, drag.height > -(size.height + 48) else { return false }
        let limit = open ? CGFloat(variants.choices.count) * min(42, size.width) : size.width
        let dx = variants.opensLeft ? -drag.width : drag.width
        return dx > -size.width && dx < limit
    }

    @ViewBuilder private func preview(open: Bool, selected: Int, step: CGFloat, width: CGFloat) -> some View {
        let direction: CGFloat = leadingEdge ? 1 : -1
        if open {
            accentChoices(selected: selected, step: step)
                .offset(x: direction * margin / 2)
        } else {
            let w: CGFloat = compact ? 50 : 62
            let h: CGFloat = compact ? 42 : 197.0 / 3
            let inset = outerKey ? max(margin / 2, (w - width) / 2) : margin / 2
            // Top-row previews must stay inside the extension's bounds.
            let rise = firstRow ? (compact ? 38.0 : 46.0) : h - (compact ? 0 : 7.0 / 3)
            Text(title)
                .font(.system(size: compact ? 28 : 38))
                .foregroundStyle(Style.ink)
                .frame(width: w, height: h)
                .background(LinearGradient(colors: [Style.previewTop, Style.previewBottom],
                                           startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: compact ? 10 : 14))
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                // The outside keys on row two have odd-width tap areas at 3×.
                // Position from the leading edge so centering and the margin
                // don't round two half pixels independently.
                .offset(x: (width - w) / 2 + direction * inset, y: -rise)
                .frame(width: width, alignment: .leading)
        }
    }

    private func accentChoices(selected: Int, step: CGFloat) -> some View {
        let count = variants.choices.count
        let offset = CGFloat(count - 1) * step / 2
        let height: CGFloat = compact ? 34 : 43
        return HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { position in
                let index = variants.opensLeft ? count - 1 - position : position
                let chosen = index == selected
                Text(variants.choices[index])
                    .font(.system(size: 22))
                    .foregroundStyle(chosen ? Style.onPrimary : Style.ink)
                    .frame(width: step, height: height)
                    .background(chosen ? Style.primaryFill : Style.key, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .fixedSize()
        .background(Style.key, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
        .offset(x: variants.opensLeft ? -offset : offset, y: -height)
    }
}

struct DeleteKey: UIViewRepresentable {
    let order: KeyPressOrder
    var action: () -> Void
    let compact: Bool

    func makeCoordinator() -> Coordinator { Coordinator(order: order, action: action) }

    private final class Button: UIButton {
        override func accessibilityActivate() -> Bool {
            guard isEnabled else { return false }
            sendActions(for: .touchDown)
            sendActions(for: .touchUpInside)
            return true
        }
    }

    func makeUIView(context: Context) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(systemName: "delete.left")
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15)
        let button = Button(configuration: config)
        button.tintColor = .label
        button.accessibilityLabel = String(localized: "Delete")
        button.addTarget(context.coordinator, action: #selector(Coordinator.startRepeating), for: .touchDown)
        button.addTarget(context.coordinator, action: #selector(Coordinator.finishPress), for: .touchUpInside)
        button.addTarget(context.coordinator, action: #selector(Coordinator.cancel), for: [.touchCancel, .touchUpOutside, .touchDragExit])
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        context.coordinator.action = action
        // UIKit positions this symbol relative to its baseline. Leave the
        // full button in place and nudge only the portrait artwork.
        button.configuration?.contentInsets = .init(top: compact ? 0 : 10.0 / 3, leading: 0, bottom: 0, trailing: 0)
    }

    static func dismantleUIView(_ button: UIButton, coordinator: Coordinator) { coordinator.cancel() }

    @MainActor final class Coordinator: NSObject {
        var action: () -> Void
        private var repeating: Task<Void, Never>?
        private var repeated = false

        private let order: KeyPressOrder

        init(order: KeyPressOrder, action: @escaping () -> Void) {
            self.order = order
            self.action = action
        }

        @objc func startRepeating() {
            cancel()
            UIDevice.current.playInputClick()
            UISelectionFeedbackGenerator().selectionChanged()
            repeated = false
            // A replacement may land while Delete is still down. Settle the
            // deletion first and stop any repeat before tracking that letter.
            order.begin(ObjectIdentifier(self), canHold: false, change: { [weak self] drag, _ in
                if drag == nil { self?.stopRepeating() }
            }) { [weak self] _, _ in
                guard let self, !self.repeated else { return }
                self.action()
            }
            repeating = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                while !Task.isCancelled, let self {
                    UIDevice.current.playInputClick()
                    repeated = true
                    action()
                    try? await Task.sleep(for: .milliseconds(75))
                }
            }
        }

        @objc func finishPress() {
            order.end(ObjectIdentifier(self), .zero)
        }

        @objc func cancel() {
            order.cancel(ObjectIdentifier(self))
        }

        private func stopRepeating() {
            repeating?.cancel()
            repeating = nil
        }
    }
}

/// All three alternatives come from one response. Swipes never request more text.
struct ReplyPager: View {
    let replies: [String]
    var meanings: [String] = []
    var selection: Binding<Int>? = nil
    var expand: ((Int) -> Void)? = nil
    let insert: (Int) -> Void
    @State private var localSelection = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let page = selection ?? $localSelection
        let selected = page.wrappedValue
        HStack(spacing: 0) {
            TabView(selection: page) {
                ForEach(Array(replies.enumerated()), id: \.offset) { index, text in
                    let meaning = meanings.indices.contains(index) ? meanings[index] : ""
                    // If the wording or its meaning would be clipped, show the full
                    // options on tap. Never insert an unseen ending from the strip.
                    ViewThatFits(in: .vertical) {
                        replyButton(text, meaning: meaning, index: index, preview: false)
                            .fixedSize(horizontal: false, vertical: true)
                        replyButton(text, meaning: meaning, index: index, preview: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if replies.count > 1 {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        page.wrappedValue = (selected + 1) % replies.count
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(selected + 1)/\(replies.count)").monospacedDigit()
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.bold)).foregroundStyle(Style.accent)
                    .padding(.horizontal, 12).frame(minWidth: 48, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next suggestion")
                .accessibilityValue("\(selected + 1) of \(replies.count)")
            }
        }
        .background(Style.accentWash, in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13).strokeBorder(Style.accentEdge).allowsHitTesting(false)
        }
        .onChange(of: replies) { _, _ in page.wrappedValue = 0 }
    }

    private func replyButton(_ text: String, meaning: String, index: Int, preview: Bool) -> some View {
        let opensPanel = preview && expand != nil
        return Button {
            if opensPanel { expand?(index) }
            else { insert(index) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: opensPanel ? "chevron.up" : "arrow.up.left")
                    .imageScale(.small).foregroundStyle(Style.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text).font(.subheadline.weight(.semibold))
                        .lineLimit(preview ? (meaning.isEmpty ? 2 : 1) : nil)
                    if !meaning.isEmpty {
                        Text(meaning).font(.caption).foregroundStyle(Style.accent)
                            .lineLimit(preview ? 1 : nil)
                    }
                }
                .multilineTextAlignment(.leading)
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(opensPanel ? String(localized: "Review the full reply before inserting")
                                      : String(localized: "Insert reply \(index + 1) of \(replies.count) in the draft"))
    }
}
#endif
