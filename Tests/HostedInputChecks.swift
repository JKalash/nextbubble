import Foundation

/// Inspect the actual hosted request builder without credentials, network or iOS.
@main enum HostedInputChecks {
    static func main() throws {
        precondition(Bundle.main.object(forInfoDictionaryKey: "TranslateAccessGroup") == nil)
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
        var settings = Preferences()
        settings.myTexts = "sure\nabc@example.com\nHELLO\nma3 mum"
        settings.aboutMe = "excluded biography"
        var client = AIClient(settings: settings, voice: nil)
        client.learned = [
            .init(id: UUID(), text: "7abibi kifik"),
            .init(id: UUID(), text: "token: excluded"),
            .init(id: UUID(), text: "email me at abc@example.com"),
            .init(id: UUID(), text: String(repeating: "👍🏽", count: 400))
        ]
        for kind in ["reply", "guidance"] {
            let input = client.hostedInput(kind: kind, language: .es)
            precondition(input["examples"] as? [String] == ["sure", "[email]", "HELLO", "ma3 mum"])
            precondition(input["personal"] as? [String] == ["7abibi kifik", "email me at [email]"])
            let body = try JSONSerialization.data(withJSONObject: input)
            precondition(!String(decoding: body, as: UTF8.self).contains("excluded"))
        }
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
}
