#if !targetEnvironment(simulator)
#error("Synthetic Bubbleprint for the isolated simulator host only")
#endif
import UIKit

@MainActor
enum BubbleprintFixture {
    // Only the isolated UI host displays these diagnostics. Never expose raw samples.
    static var status: String?

    static func prepare() {
        let environment = ProcessInfo.processInfo.environment
        guard Vault.host.hasSuffix(".invalid") else { return }
        do {
            if environment["CHECK_LEARNING"] == "1" {
                guard LiveSession.current() != nil else { status = "Missing signed-in profile"; return }
                let typing = try TypingStyle.load()
                let edits = try EditMemory.load()
                let portrait = typing.portrait
                let words = portrait?.lexicon ?? VoicePortrait.Lexicon()
                let noWords = words.substitutions.isEmpty && words.phrases.isEmpty &&
                    words.emoji.isEmpty && words.avoid.isEmpty
                let empty = noWords && portrait?.signature == nil && !edits.hasPractice && edits.pairs.isEmpty && typing.samples == 0 &&
                    (portrait?.moves.isEmpty ?? true) && (portrait?.pending.isEmpty ?? true) &&
                    (portrait?.history?.isEmpty ?? true)
                let summary = empty ? "empty" : "practice: " + edits.practice.cues.map(\.title).joined(separator: ", ")
                status = "typing=\(typing.enabled) edits=\(edits.enabled) " + summary
                return
            }
            guard Vault.host.hasPrefix("qr-roundtrip-"), environment["SEED_PRINT"] == "1" else { return }
            let owner = try Vault.captureContext()
            guard !owner.hasLogin else { status = "Expected an offline profile"; return }
            var profile = VoicePortrait()
            profile.collect("waittt tell me everything")
            profile.merge(.init(moves: [.init(topic: "soft_pause", pattern: "You stretch the pause before a question.", evidence: "waittt")],
                                plain: "Why?", styled: "Why?", signature: "Quietly curious"), lines: ["waittt tell me everything"])
            if environment["CHECK_QR"] == "1" {
                profile.lexicon = .init(phrases: [.init(text: "private phrase", count: 2)])
                status = try roundTrip(profile)
                return
            }
            profile.lexicon = .init(phrases: [.init(text: "waittt", count: 2)])
            try TypingStyle.update(owner: owner) { style in
                style.setEnabled(true)
                style.portrait = profile
            }
        } catch {
            status = "Bubbleprint fixture failed: \(error)"
        }
    }

    private static func roundTrip(_ profile: VoicePortrait) throws -> String {
        let code = try BubbleprintLinks.compact(profile)
        guard let png = BubbleprintLinks.qr(code)?.pngData() else { return "QR rendering failed" }
        let result: String
        do { result = try BubbleprintLinks.decodeImage(png) }
        catch { return "QR image decoding failed: \(error)" }
        guard code == result else { return "QR payload changed" }
        let recovered = try VoicePortrait.importData(BubbleprintEnvelope.readOffline(result))
        guard !recovered.enabled, recovered.lexicon == nil, recovered.moves.first?.evidence == nil,
              recovered.moves.first?.pattern == profile.moves.first?.pattern,
              recovered.seed == profile.seed else { return "QR import mismatch" }
        return "QR round trip verified"
    }
}
