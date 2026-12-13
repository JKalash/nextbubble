import Foundation

// Synthetic, in-memory edits only. Use the same learner and formatter as the
// keyboard. This experiment never reads Vault or enables translation styling.
@main
struct VoiceStudyFormatter {
    struct Draft: Codable {
        let lang: String
        let text: String
    }

    // No training text is exported. Verify these labels against the Node
    // fixtures whenever the learner or practice filtering changes.
    static func practiceCues() throws {
        var labels = [String:[String]]()
        let scenes = [
            "casual": ["idk which jacket", "pls take the blue one", "btw leave a note"],
            "neutral": ["I like the green coat.", "Please take the blue one.", "Leave a note."]
        ]
        for (name, lines) in scenes {
            var profile = EditMemory()
            profile.setEnabled(true)
            let votes = lines.compactMap(DraftStyle.practice)
            guard votes.count == 3 else { throw StudyError.filteredFixture }
            profile.learnPractice(votes)
            let cues = profile.hints(language: .en, mixed: false)
            guard profile.hints(language: .es, mixed: false) == cues,
                  profile.hints(language: .en, mixed: true) == cues else { throw StudyError.unexpectedCues }
            labels[name] = cues.map(\.rawValue)
            profile.setEnabled(false)
            guard profile.hints(language: .en, mixed: false).isEmpty else { throw StudyError.unexpectedCues }
        }
        FileHandle.standardOutput.write(try JSONEncoder().encode(labels))
    }

    static func main() throws {
        if CommandLine.arguments.dropFirst().first == "--practice-cues" { return try practiceCues() }
        var edits = EditMemory()
        edits.setEnabled(true)
        let fixtures: [(ChatLanguage, Bool, String, String)] = [
            (.en, false, "let me check first", "lemme check first"),
            (.en, false, "let me ask", "lemme ask"),
            (.en, false, "i don't know yet", "idk yet"),
            (.en, false, "i don’t know tbh", "idk tbh"),
            (.en, false, "what about you?", "wbu?"),
            (.en, false, "omw what about you?", "omw wbu?"),
            (.es, false, "qué haces ahora?", "q haces ahora?"),
            (.es, false, "qué dijiste?", "q dijiste?"),
            (.es, false, "por qué mañana?", "xq mañana?"),
            (.es, false, "por qué te vas?", "xq te vas?"),
            (.es, false, "puedes esperar por favor?", "puedes esperar porfa?"),
            (.es, false, "me llamas por favor?", "me llamas porfa?"),
            (.en, true, "merci habibi", "merci hbb"),
            (.en, true, "almost there habibi", "almost there hbb"),
            (.en, true, "bokra works", "bkra works"),
            (.en, true, "ok bokra", "ok bkra"),
            (.en, true, "bess shway", "bess chwe"),
            (.en, true, "wait shway", "wait chwe")
        ]
        for (language, mixed, before, after) in fixtures {
            guard let pair = EditMemory.Pair(source:.reply, language:language, before:before, after:after, mixed:mixed)
            else { throw StudyError.filteredFixture }
            edits.learn(pair)
        }
        let input = try JSONDecoder().decode([Draft].self, from:FileHandle.standardInput.readDataToEndOfFile())
        let output = try input.map { draft in
            guard ["en","es","mixed"].contains(draft.lang) else { throw StudyError.unknownLanguage }
            return edits.styled(draft.text, language:draft.lang == "es" ? .es : .en, mixed:draft.lang == "mixed")
        }
        FileHandle.standardOutput.write(try JSONEncoder().encode(output))
    }
    enum StudyError: Error { case filteredFixture, unknownLanguage, unexpectedCues }
}
