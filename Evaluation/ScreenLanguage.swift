import Foundation

/// Route the fictional incoming contrasts through the real capture and
/// language logic. No model, profile, network, logging of text or Keychain.
@main enum ScreenLanguage {
    private struct Sample: Decodable {
        let id: String
        let text: String
        let prior: String
    }

    static func main() throws {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let rows = try JSONDecoder().decode([Sample].self, from: data)
        for row in rows {
            let capture = try ChatCapture(title: nil, lines: [
                .init(speaker: .me, text: row.prior),
                .init(speaker: .them, text: row.text)
            ]).reviewedForKeyboard()
            let thread = capture.thread
            let language = thread.languageForReply
            let context = AIClient.ReplyContext(thread, language: language ?? .en, reviewedScreen: thread)
            precondition(context.screenTurns == nil)
            precondition(context.turns.map(\.speaker) == [.me, .them])
            let route = context.explicitStop ? "stop" :
                ChatThread.needsQuestion(context.turns) ? "question" :
                context.mixed ? "mixed" : language?.rawValue ?? "fallback"
            print(row.id, route)
        }
    }
}
