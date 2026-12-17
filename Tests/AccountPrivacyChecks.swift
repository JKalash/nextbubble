// Compile together with Hosted/App/AccountPrivacy.swift only. No Keychain,
// Apple account, device, simulator or network is involved in this check.
import Foundation

struct TranslateIssue: Error { init(_ message: String) {} }
struct LiveAccount: Decodable {}
struct Preferences {
    var automaticReplies: Bool?
    var automaticScreenshotsSince: Date?
    var automaticSelections: Bool?
}

struct LiveSession {
    let token: String
    let account: LiveAccount
    let host: String
    @MainActor func save() throws {
        Vault.current = self
        Vault.epoch += 1
    }
}

@MainActor enum Vault {
    typealias CaptureContext = Int
    static var epoch = 0
    static var current: LiveSession?
    static func activeSession() throws -> LiveSession? { current }
    static func captureContext() throws -> CaptureContext { epoch }
}

@MainActor enum LiveService {
    static let host = "synthetic.invalid"
    static var discard: [String] = []
    static var duringRequest: (() -> Void)?
    static func call<T: Decodable>(_ path: String, data: [String:String]? = nil,
                                   token: String? = nil) async throws -> T {
        let json: String
        switch path {
        case "challenge":
            json = #"{"nonce":"challenge"}"#
        case "sign-in":
            precondition(data == ["code":"code","nonce":"challenge"])
            duringRequest?()
            json = #"{"token":"first","account":{}}"#
        case "logout":
            discard.append(token!)
            json = #"{"ok":true}"#
        default: fatalError("Unexpected call")
        }
        return try JSONDecoder().decode(T.self,from:Data(json.utf8))
    }
}

@main
struct AccountPrivacyChecks {
    @MainActor static func main() async throws {
        let start = ContinuousClock.now
        let idle = try await AccountSignIn.prepare(started: start.advanced(by: .seconds(-241)))
        let expired = await idle.waitForIdleExpiry()
        precondition(expired && idle.idleDeadline == start.advanced(by: .seconds(-1)))
        let fresh = try await AccountSignIn.prepare(started: start)
        let timer = Task { await fresh.waitForIdleExpiry() }
        timer.cancel()
        let retired = await timer.value
        precondition(!retired && fresh != idle)
        print("PASS idle challenge expiry and cancellation")
        for event in ["switched","signedOutAgain","dismissed","success"] {
            Vault.current = nil
            LiveService.discard = []
            let attempt = try await AccountSignIn.prepare()
            precondition(attempt.proposedMode(from: nil) == nil)
            precondition(attempt.proposedMode(from: (Vault.epoch, true)) == true)
            precondition(attempt.proposedMode(from: (Vault.epoch, false)) == false)
            precondition(attempt.proposedMode(from: (Vault.epoch - 1, true)) == nil)
            var visible = true
            LiveService.duringRequest = {
                switch event {
                case "switched","signedOutAgain":
                    let newer = LiveSession(token:"second",account:LiveAccount(),host:LiveService.host)
                    try! newer.save()
                    if event == "signedOutAgain" { Vault.current = nil }
                case "dismissed": visible = false
                default: break
                }
            }
            let response = try? await attempt.exchange(code:"code") { visible }
            let expected = event == "success" ? "first" : event == "switched" ? "second" : nil
            precondition(Vault.current?.token == expected)
            precondition((response != nil) == (event == "success"))
            precondition(LiveService.discard == (event == "success" ? [] : ["first"]))
            print("PASS sign-in",event)
        }

        var settings = Preferences()
        let undecided = AutomaticSources(settings)
        precondition(undecided.copies == nil)
        let proposedCopy = AutomaticSources(settings, proposing: true)
        let proposedTap = AutomaticSources(settings, proposing: false)
        precondition(proposedCopy.copies == true && proposedCopy.description.contains("paused drafts"))
        precondition(proposedTap.copies == false && !proposedTap.description.contains("new copies"))
        precondition(!proposedCopy.screenshots && !proposedCopy.selections)
        precondition(settings.automaticReplies == nil)
        precondition(AutomaticSources(Preferences(automaticSelections: true), proposing: true).copies == nil)
        precondition(AutomaticSources(Preferences(automaticScreenshotsSince: Date()), proposing: true).copies == nil)
        settings.automaticReplies = false
        let manual = AutomaticSources(settings)
        precondition(manual != undecided && manual != proposedTap)
        precondition(AutomaticSources(settings, proposing: true) == manual)
        settings.automaticSelections = true
        let highlights = AutomaticSources(settings)
        precondition(highlights != manual && highlights.description.contains("highlighted"))
        precondition(!highlights.description.contains("copies"))
        settings.automaticReplies = true
        let copies = AutomaticSources(settings)
        precondition(copies.description.contains("copies") && copies.description.contains("drafts"))
        precondition(!copies.description.contains("screenshots"))
        settings.automaticScreenshotsSince = Date()
        let all = AutomaticSources(settings)
        precondition(all.description.contains("Turn off AI help in Account."))
        precondition(all != copies && all.description.contains("screenshots"))
        precondition(AutomaticSources(settings, proposing: false) == all)
        print("PASS signed-out choice is scoped to its session and never overrides a saved mode")
        print("PASS independent automatic sharing disclosures")
    }
}
