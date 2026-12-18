#if !targetEnvironment(simulator)
#error("Synthetic Bubbleprint for the isolated simulator host only")
#endif
import UIKit

@MainActor
enum BubbleprintFixture {
    // Exercise the real Core Image and Vision pipeline before showing the profile.
    static func prepare() {
        guard Vault.host.hasPrefix("qr-roundtrip-"), Vault.host.hasSuffix(".invalid"),
              ProcessInfo.processInfo.environment["SEED_PRINT"] == "1" else { return }
        let owner = try! Vault.captureContext()
        precondition(!owner.hasLogin)
        var profile = VoicePortrait()
        profile.collect("waittt tell me everything")
        profile.merge(.init(moves:[.init(topic:"soft_pause",pattern:"You stretch the pause before a question.",evidence:"waittt")],
                            plain:"Why?",styled:"Why?",signature:"Quietly curious"),lines:["waittt tell me everything"])
        let code = try! BubbleprintLinks.compact(profile)
        let png = BubbleprintLinks.qr(code)!.pngData()!
        // Test the same scan function as the picker with an actual image.
        let result = try! BubbleprintLinks.decodeImage(png)
        precondition(code == result)
        let bytes = try! BubbleprintEnvelope.readOffline(result)
        let recovered = try! VoicePortrait.importData(bytes)
        precondition(!recovered.enabled && recovered.moves.first?.evidence == nil &&
            recovered.moves.first?.pattern == profile.moves.first?.pattern && recovered.seed == profile.seed)
        try! TypingStyle.update(owner:owner) { style in
            style.setEnabled(true)
            style.portrait = profile
        }
    }
}
