import Foundation
import CoreGraphics

@main enum TypingChecks {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ why: String) {
            precondition(condition, why)
            count += 1
        }
        let id = UUID()
        func field(_ before: String, document: UUID? = nil, selection: String? = nil, after: String = "") -> DraftExcerpt {
            DraftExcerpt(document: document ?? id, before: before, selected: selection, after: after)
        }
        func typeWord(_ word: String, prefix: String = "") -> TypingCorrection {
            var input = TypingCorrection()
            var before = prefix
            for key in word {
                precondition(input.key(String(key), at: field(before)) == nil)
                before.append(key)
            }
            return input
        }

        let add = TypingCorrection.Change(remove:"",insert:"!")
        let long = String(repeating:"a",count:40) + " b"
        check(add.matches(field("ok!"),from:field("ok")), "accept an ordinary key")
        check(add.matches(field("ok!",after:" later"),from:field("ok",selection:"?",after:" later")), "replace a selection")
        check(add.matches(field(String(long.dropFirst()) + "!"),from:field(long)), "allow the host window to slide")
        check(!add.matches(field("other!"),from:field("ok")), "a matching last key cannot authorize another draft")
        check(!add.matches(field("ok!",document:UUID()),from:field("ok")), "an identical draft in another field is different")
        check(!add.matches(field("ok!",after:" changed"),from:field("ok")), "changed trailing text")
        check(!add.matches(field("ok!",selection:"changed"),from:field("ok")), "unexpected selection")
        let delete = TypingCorrection.Change(remove:"👩🏽‍💻",insert:"")
        check(delete.matches(field("x" + long),from:field(long + "👩🏽‍💻")), "emoji deletion revealing older text")
        check(!delete.matches(field("ab"),from:field("abc")), "a different deletion")
        for (typo, expected) in TypingCorrection.replacements {
            let prefix = "❤️ ma3mum "
            var input = typeWord(typo, prefix: prefix)
            let typed = prefix + typo
            guard let change = input.key(" ", at: field(typed)) else { fatalError("Missed \(typo)") }
            check(typed.hasSuffix(change.remove), "remove just the typo suffix")
            let result = String(typed.dropLast(change.remove.count)) + change.insert
            check(result == prefix + expected + " ", "correct \(typo) at Space")
            guard let undo = input.backspace(at: field(result)) else { fatalError("Missed undo for \(typo)") }
            check(result.hasSuffix(undo.remove), "undo touches only the changed suffix")
            check(String(result.dropLast(undo.remove.count)) + undo.insert == typed, "restore \(typo)")
            check(input.key(" ", at: field(typed)) == nil, "accept original spelling after undo")
        }
        for word in ["teh.com", "@teh", "#teh", "3layye", "7abibi", "ñ", "jajaja", "tehh", "Teh", "TEH", "ma3té", "🙂teh"] {
            var input = typeWord(word)
            check(input.key(" ", at: field(word)) == nil, "leave \(word) alone")
        }
        var input = TypingCorrection()
        check(input.key(" ", at: field("teh")) == nil, "never correct an existing word")
        check(input.key("teh", at: field("")) == nil && input.key(" ", at: field("teh")) == nil, "never correct a paste")
        for draft in [field("teh", document: UUID()), field("teh", selection: "text"), field("teh", after: "x"), field("hey"), nil] {
            var input = typeWord("teh")
            check(input.key(" ", at: draft) == nil, "guard changed or unsupported field")
        }
        for draft in [field("the ", document: UUID()), field("the ", selection: "text"), field("the ", after: "x"),
                      field("other the "), field("other "), nil] {
            var input = typeWord("teh")
            _ = input.key(" ", at: field("teh"))
            check(input.backspace(at: draft) == nil, "guard changed or unsupported undo")
        }

        // Exercise the broader rules apart from the hand-reviewed exceptions.
        let english = [
            "wrold":"world", "freind":"friend", "chekc":"check", "beuatiful":"beautiful",
            "mornign":"morning", "happne":"happen", "pleawe":"please",
            "thabks":"thanks", "messafe":"message", "grwat":"great", "workimg":"working",
            "messagge":"message", "thannks":"thanks", "abbout":"about",
            "langauge":"language", "keybaord":"keyboard", "conversaton":"conversation", "impotant":"important",
        ]
        let spanish = [
            "mañaan":"mañana", "porqeu":"porque", "vmaos":"vamos", "encatna":"encanta",
            "gracuas":"gracias", "puwdo":"puedo", "quedamks":"quedamos", "quieor":"quiero",
            "esttamos":"estamos", "grracias":"gracias", "trabaar":"trabajar", "quedmos":"quedamos"
        ]
        for (language, examples) in [(ChatLanguage.en, english), (.es, spanish)] {
            for (misspelled, expected) in examples {
                check(TypingCorrection.correction(for: misspelled, language: language) == expected, "fix \(misspelled)")
                var input = typeWord(misspelled)
                guard let edit = input.key(" ", at: field(misspelled), language: language) else { fatalError("missed \(misspelled)") }
                check(misspelled.dropLast(edit.remove.count) + edit.insert == expected + " ", "apply \(misspelled)")
            }
        }
        let localized: [(ChatLanguage, String, String)] = [
            (.en, "messagge", "message"), (.es, "grracias", "gracias"),
            (.fr, "bonjoru", "bonjour"), (.it, "garzie", "grazie"),
            (.pt, "amanãh", "amanhã"), (.de, "dnake", "danke")
        ]
        for language in ChatLanguage.allCases {
            for (target, typed, expected) in localized {
                var input = typeWord(typed)
                let edit = input.key(" ", at: field(typed), language: language)
                if target != language {
                    check(edit == nil, "leave foreign typo \(typed) alone in \(language)")
                } else if let edit {
                    let result = String(typed.dropLast(edit.remove.count)) + edit.insert
                    check(result == expected + " ", "correct \(typed) in \(language)")
                    let undo = input.backspace(at: field(result))
                    check(undo.map { String(result.dropLast($0.remove.count)) + $0.insert } == typed, "undo \(typed)")
                } else { fatalError("missed \(typed) in \(language)") }
            }
            var protected = ["adn", "ça", "là", "mañana", "açúcar", "grüße", "perché"]
            if language != .en { protected.append("teh") }
            for word in protected {
                var input = typeWord(word)
                check(input.key(" ", at: field(word), language: language) == nil, "preserve \(word) for \(language)")
            }
        }
        let untouched = [
            "being", "saying", "taking", "shipping", "latter", "honesty", "loving", "lively", "layer", "diner",
            "thirty", "trade", "sober", "conform", "diving", "fiend", "through", "though", "angle", "angel",
            "quite", "quiet", "three", "trail", "trial", "from", "form", "their", "there", "tired", "tried",
            "ahora", "agora", "tarde", "donde", "gracia", "cuando", "cuanto", "cuento", "luego", "juego",
            "tambien", "también", "manana", "mañana", "viernes", "siempre", "estoy", "porfa", "hola", "ola",
            "habibi", "habibti", "ma3mum", "yalla", "ma3té", "3layye", "7abibi", "2e2dar", "7elwe", "ra7",
            "bonjour", "demain", "merci", "mañana2", "كيف", "tbh", "idk", "brb", "tmrw", "gonna", "thnks",
            "thx", "jajaja", "omg", "im", "heyyy", "pleeeease", "thaanks", "thankss", "sorrry", "holaaa",
            "graciass", "soooo", "helloo", "hii", "hahaha", "fooTeh", "Thabks", "TOMOROW", "Sofia", "Marta",
            "thabks.com", "teh.es", "teh...", "waht.net", "https://teh", "x@teh", "#thabks", "g.raicas",
            "THABKS", "teh123", "7thabks", "mañana3", "user_teh", "file/teh", "🙂teh"
        ]
        for word in untouched {
            var input = typeWord(word)
            check(input.key(" ", at: field(word)) == nil, "leave \(word) unchanged")
        }
        for separator in [",", "!", "?", ":", ";", "…", " "] {
            let prefix = "👍 ¿"
            let typo = separator == " " ? "graicas." : "graicas"
            let expected = separator == " " ? "gracias." : "gracias"
            var input = typeWord(typo, prefix: prefix)
            let original = prefix + typo
            guard let change = input.key(separator, at: field(original)) else { fatalError("missed \(separator)") }
            let result = String(original.dropLast(change.remove.count)) + change.insert
            check(result == prefix + expected + separator, "preserve punctuation \(separator)")
            guard let undo = input.backspace(at: field(result)) else { fatalError("undo \(separator)") }
            check(result.dropLast(undo.remove.count) + undo.insert == original, "undo \(separator)")
            check(input.key(separator, at: field(original)) == nil, "accept original after undo")
        }

        for (word, suggestion, removed) in [("tambièn","también","èn"), ("teh","the","eh"),
                                          ("dont","don't","t"), ("esto","estoy",""), ("7abibi","7abibi","")] {
            let original = "🙂 " + word
            var input = typeWord(word, prefix: "🙂 ")
            guard let edit = input.accept(suggestion, replacing: word, at: field(original)) else { fatalError("accept \(word)") }
            check(edit.remove == removed, "replace only divergence for \(word)")
            let result = String(original.dropLast(edit.remove.count)) + edit.insert
            check(result == "🙂 " + suggestion + " ", "accept suggestion \(suggestion)")
            let undo = input.backspace(at: field(result))
            if word == suggestion {
                check(undo == nil, "unchanged choice has no receipt")
            } else {
                check(undo.map { String(result.dropLast($0.remove.count)) + $0.insert } == original, "undo \(suggestion)")
            }
        }
        for draft in [field("other"), field("xteh"), field("@teh"), field("teh", selection: "yes"),
                      field("teh", after: "text"), field("teh ")] {
            var manual = TypingCorrection()
            check(manual.accept("the", replacing: "teh", at: draft) == nil, "reject stale or partial suggestion")
        }
        for bad in ["", " ", "foo\nbar", "oops "] {
            var manual = TypingCorrection()
            check(manual.accept(bad, replacing: "teh", at: field("teh")) == nil, "reject invalid manual suggestion")
        }
        // A host may expose a fixed-length suffix of the draft at the caret.
        let longPrefix = String(repeating:"the plan for tomorrow is ",count:5)
        func clipped(_ before:String, width:Int = 48) -> DraftExcerpt {
            field(String(before.suffix(width)))
        }
        for (typo, fixed) in [("teh","the"),("graicas","gracias"),("messagge","message"),("tomorow","tomorrow")] {
            var input = TypingCorrection()
            var full = longPrefix
            for letter in typo {
                _ = input.key(String(letter),at:clipped(full))
                full.append(letter)
            }
            guard let edit = input.key(" ",at:clipped(full)) else { fatalError("missed clipped \(typo)") }
            let corrected = String(full.dropLast(edit.remove.count)) + edit.insert
            check(corrected == longPrefix + fixed + " ","correct a full word across moving windows")
            let undo = input.backspace(at:clipped(corrected))
            check(undo.map { String(corrected.dropLast($0.remove.count)) + $0.insert } == full,
                  "undo a correction across moving windows")
        }
        for width in [6, 32, 48, 80] {
            var stale = TypingCorrection()
            var full = longPrefix
            for letter in "teh" {
                _ = stale.key(String(letter),at:clipped(full,width:width))
                full.append(letter)
            }
            let other = String(repeating:"x",count:width-4) + " teh"
            check(stale.key(" ",at:field(other)) == nil,"never accept an unrelated prefix of the same length")
        }
        for prefix in ["",longPrefix] {
            for (typed, deletes, remainder, fix) in [("tehx",1,"teh","the"),("graicasxx",2,"graicas","gracias"),
                                                     ("teh.",1,"teh","the")] {
                var input = TypingCorrection()
                var full = prefix
                for letter in typed {
                    _ = input.key(String(letter),at:clipped(full))
                    full.append(letter)
                }
                for _ in 0..<deletes {
                    check(input.backspace(at:clipped(full)) == nil,"ordinary delete uses the host")
                    full.removeLast()
                }
                guard let edit = input.key(" ",at:clipped(full)) else { fatalError("no correction after deleting in \(typed)") }
                let result = String(full.dropLast(edit.remove.count)) + edit.insert
                check(result == prefix + fix + " ","autocorrect after backspace")
                let undo = input.backspace(at:clipped(result))
                check(undo.map { String(result.dropLast($0.remove.count)) + $0.insert } == prefix + remainder,
                      "undo after backspace restores the edited spelling")
                check(input.key(" ",at:clipped(full)) == nil,"accept the edited spelling after undo")
            }
        }
        for moved in [field("other tehx"),field("tehx",after:"rest"),field("tehx",selection:"old"),
                      field("tehx",document:UUID()),nil] {
            var input = typeWord("tehx")
            _ = input.backspace(at:moved)
            check(input.key(" ",at:field("teh")) == nil,"do not correct after an unverified delete")
        }
        var existing = TypingCorrection()
        _ = existing.backspace(at:field("tehx"))
        check(existing.key(" ",at:field("teh")) == nil,"deleting a pasted character cannot authorize correction")
        let now = ContinuousClock.now
        var shift = ShiftState()
        shift.tap(at: now)
        check(shift.mode == .once, "shift once")
        shift.consumed()
        check(shift.mode == .off, "consume single shift")
        shift.tap(at: now)
        shift.tap(at: now + .milliseconds(200))
        shift.consumed()
        check(shift.mode == .locked, "double-tap holds shift")
        shift.tap(at: now + .milliseconds(225))
        check(shift.mode == .off, "release caps lock")
        shift.tap(at: now)
        shift.tap(at: now + .milliseconds(400))
        check(shift.mode == .off, "two separate taps turn shift off")

        for (key, first) in [("n","Ñ"), ("e","É"), ("a","Á"), ("?","¿"), ("!","¡"), ("s","ẞ")] {
            let options = KeyVariants(base: key, uppercase: true, opensLeft: false)
            check(options.choices.first == key.uppercased(), "stationary hold keeps \(key)")
            check(options.choices.dropFirst().first == first, "first slide for \(key)")
        }
        for left in [true, false] {
            let options = KeyVariants(base: "a", uppercase: false, opensLeft: left)
            let direction: CGFloat = left ? -1 : 1
            check(options.choices[options.index(drag: 0, step: 32)] == "a", "stationary hold")
            check(options.choices[options.index(drag: direction * 12, step: 32)] == "a", "finger drift")
            check(options.choices[options.index(drag: direction * 32, step: 32)] == "á", "intentional accent")
            check(options.index(drag: direction * 34, step: 32) == 1, "slide inward")
            check(options.index(drag: -direction * 17, step: 32) == 0, "clamp outer edge")
            check(options.index(drag: direction * 1_000, step: 32) == options.choices.count - 1, "clamp end")
        }
        var changed = typeWord("teh", prefix: "old ")
        check(changed.key(" ", at: field("new teh")) == nil, "replaced draft with same suffix remains untouched")
        changed = typeWord("te", prefix: "original ")
        _ = changed.key("h", at: field("replacement te"))
        check(changed.key(" ", at: field("replacement teh")) == nil, "do not resume a stale partial correction")

        check(KeyPage.letters.rows.map { $0.joined() } == ["qwertyuiop", "asdfghjkl", "zxcvbnm"], "English key rows")
        for page in [KeyPage.numbers, .symbols] {
            for key in [" ", "\n", "'", "’", "¿", "¡"] {
                check(page.afterTyping(key) == .letters, "resume letters after \(key)")
            }
            for key in ["1", "5", ":", ".", ",", "-", "/", "€"] {
                check(page.afterTyping(key) == page, "keep number and symbol access after \(key)")
            }
        }

        for size in [CGSize(width: 310, height: 190), CGSize(width: 385, height: 234),
                     CGSize(width: 780, height: 155), CGSize(width: 1024, height: 240)] {
            let start = CGPoint(x: NumberSlide.toggleWidth(size.width) / 2, y: size.height * 0.875)
            func end(_ x: CGFloat, _ y: CGFloat) -> NumberSlide {
                NumberSlide.destination(from: start, to: CGPoint(x: x, y: y), in: size)
            }
            check(end(start.x, start.y) == .showNumbers, "tap still toggles")
            let edge = CGPoint(x: size.width * 0.15, y: size.height * 0.75)
            check(NumberSlide.destination(from: edge, to: CGPoint(x: edge.x + 2, y: edge.y - 2), in: size) == .showNumbers,
                  "minor tap drift leaves numbers visible")
            for (row, keys) in ["1234567890", "-/:;()$&@\"", ".,?!'"].enumerated() {
                let left: CGFloat = row == 2 ? 0.15 : 0
                let y = (CGFloat(row) + 0.5) * size.height / 4
                for (column, key) in keys.enumerated() {
                    let x = size.width * (left + (CGFloat(column) + 0.5) * (1 - 2 * left) / CGFloat(keys.count))
                    check(end(x, y) == .insert(String(key)), "slide to \(key) at \(size.width) points")
                }
            }
            check(end(1, size.height * 0.625) == .cancel, "never trigger page modifiers while sliding")
            check(end(size.width - 1, size.height * 0.625) == .cancel, "never trigger Delete while sliding")
            check(end(size.width / 2, start.y) == .cancel, "never trigger Space while sliding")
            check(end(size.width - 1, start.y) == .cancel, "never trigger Return while sliding")
            check(end(start.x, -1) == .cancel && end(size.width, 0) == .cancel, "slide off keyboard cancels")
        }
        check(NumberSlide.destination(from: .zero, to: .zero, in: .zero) == .cancel, "empty keyboard has no keys")
        // Composed characters from the system keyboard remain intact at word boundaries.
        for item in ["😂", "❤️", "❤️‍🔥", "😮‍💨", "👍🏽", "🇪🇸", "👩🏿‍💻"] {
            var typo = typeWord("teh")
            check(typo.key(item, at: field("teh")) == nil && typo.key(" ", at: field("teh" + item)) == nil,
                  "emoji \(item) never rewrites adjacent text")
        }
        // Emoji word autosuggestions: multilingual, accent-insensitive, tap-only (never on Space).
        check(EmojiSuggestions.matches(for: "fire") == ["🔥"], "English emoji keyword")
        check(EmojiSuggestions.matches(for: "Fire") == ["🔥"], "case-insensitive emoji keyword")
        check(EmojiSuggestions.matches(for: "café") == ["☕️"] && EmojiSuggestions.matches(for: "cafe") == ["☕️"], "accent-insensitive emoji keyword")
        check(EmojiSuggestions.matches(for: "corazón").first == "❤️" && EmojiSuggestions.matches(for: "corazon").first == "❤️", "Spanish emoji keyword")
        check(EmojiSuggestions.matches(for: "gracias").first == "🙏" && EmojiSuggestions.matches(for: "merci").first == "🙏" && EmojiSuggestions.matches(for: "danke").first == "🙏", "multilingual thanks emoji")
        check(EmojiSuggestions.matches(for: "asdfgh").isEmpty, "unknown word has no emoji suggestion")
        check(EmojiSuggestions.isEmoji("🔥") && !EmojiSuggestions.isEmoji("fire"), "isEmoji distinguishes emoji from words")
        var emojiDraft = TypingCorrection()
        let emojiField = field("that is fire")
        let emojiChange = emojiDraft.accept("🔥", replacing: "fire", at: emojiField)
        check(emojiChange?.remove == "fire" && emojiChange?.insert == "🔥 ", "tapping emoji suggestion replaces the word")
        let emojiUndo = emojiDraft.backspace(at: field("that is 🔥 "))
        check(emojiUndo?.remove == "🔥 " && emojiUndo?.insert == "fire", "backspace restores word after emoji suggestion")
        var spaceEmoji = typeWord("fire")
        check(spaceEmoji.key(" ", at: field("fire")) == nil, "space never auto-replaces a word with an emoji")

        // Regional spelling dictionary & currency layout (en_GB vs en_US, es_ES vs es_MX, pt_PT vs pt_BR, £ / € / $).
        let pool = ["en_US", "en_GB", "en_AU", "es_ES", "es_MX", "pt_BR", "pt_PT", "fr_FR", "fr_CA", "de_DE", "it_IT"]
        check(KeyboardLocale.checkerLanguage(for: .en, preferredLanguages: ["en-GB", "es-ES"], region: "GB", available: pool) == "en_GB",
              "British English preferred language picks en_GB over en_US")
        check(KeyboardLocale.checkerLanguage(for: .en, preferredLanguages: ["en"], region: "GB", available: pool) == "en_GB",
              "UK region picks en_GB when preferred language has no region")
        check(KeyboardLocale.checkerLanguage(for: .en, preferredLanguages: ["en-US"], region: "US", available: pool) == "en_US",
              "US English preferred language picks en_US")
        check(KeyboardLocale.checkerLanguage(for: .pt, preferredLanguages: ["pt-PT"], region: "PT", available: pool) == "pt_PT",
              "European Portuguese picks pt_PT over pt_BR")
        check(KeyboardLocale.checkerLanguage(for: .es, preferredLanguages: ["es-MX"], region: "MX", available: pool) == "es_MX",
              "Mexican Spanish picks es_MX over es_ES")
        check(KeyboardLocale.checkerLanguage(for: .fr, preferredLanguages: ["fr-CA"], region: "CA", available: pool) == "fr_CA",
              "Canadian French picks fr_CA over fr_FR")
        check(KeyboardLocale.primaryCurrency(preferredLanguages: ["en-GB"], region: "GB", currencySymbol: "£") == "£", "UK uses £")
        check(KeyboardLocale.primaryCurrency(preferredLanguages: ["es-ES"], region: "ES", currencySymbol: "€") == "€", "Eurozone uses €")
        check(KeyboardLocale.primaryCurrency(preferredLanguages: ["en-US"], region: "US", currencySymbol: "$") == "$", "US uses $")
        check(KeyPage.numbers.rows(currency: "£")[1].contains("£") && !KeyPage.numbers.rows(currency: "£")[1].contains("$"),
              "UK numbers page shows £ instead of $")
        check(KeyPage.symbols.rows(currency: "£")[1].contains("$") && !KeyPage.symbols.rows(currency: "£")[1].contains("£"),
              "UK symbols page moves $ into symbols")
        check(KeyPage.numbers.rows(currency: "€")[1].contains("€") && KeyPage.symbols.rows(currency: "€")[1].contains("$"),
              "Euro numbers page shows € and moves $ into symbols")
        check(KeyVariants(base: "£", uppercase: false, opensLeft: true).choices.contains("$"), "holding £ offers $")
        for ukWord in ["colour", "favourite", "realise", "organise", "centre", "behaviour", "cancelled"] {
            check(TypingCorrection.correction(for: ukWord, language: .en) == nil, "UK spelling \(ukWord) stays intact")
        }

        for width: CGFloat in [310, 385, 780, 1024] {
            let toggle = NumberSlide.toggleWidth(width)
            let enter = NumberSlide.returnWidth(width)
            check(width - toggle - 39 - enter >= 100, "space stays usable with globe")
            let size = CGSize(width: width, height: 200)
            let gesture = NumberSlide.destination(from: CGPoint(x: toggle / 2, y: 180),
                                                  to: CGPoint(x: toggle + 22, y: 180), in: size)
            check(gesture == .cancel, "123 slide over the leading edge of Space cancels")
        }
        print("Passed \(count) typing checks")
    }
}
