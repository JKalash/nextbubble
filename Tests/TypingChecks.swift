import Foundation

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
            check(options.choices.first == first, "first variant for \(key)")
        }
        for left in [true, false] {
            let options = KeyVariants(base: "a", uppercase: false, opensLeft: left)
            let direction: CGFloat = left ? -1 : 1
            check(options.index(drag: 0, step: 32) == 0, "stationary accent")
            check(options.index(drag: direction * 34, step: 32) == 1, "slide inward")
            check(options.index(drag: -direction * 17, step: 32) == 0, "clamp outer edge")
            check(options.index(drag: direction * 1_000, step: 32) == options.choices.count - 1, "clamp end")
        }
        print("Passed \(count) typing checks")
    }
}
