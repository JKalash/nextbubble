import Foundation

/// A login may only replace the same signed-out state that requested it.
/// In particular, signing in and back out rotates the guest capture epoch.
@MainActor
struct AccountSignIn: Equatable {
    private struct Challenge: Decodable { let nonce: String }
    private struct Grant: Decodable { let token: String; let account: LiveAccount }
    // The server expires challenges after five minutes. Count from the
    // request start, including sleep, and reserve time for the Apple sheet.
    let idleDeadline: ContinuousClock.Instant
    let nonce: String
    private let guest: Vault.CaptureContext

    func proposedMode(from choice: (owner: Vault.CaptureContext, automatic: Bool)?) -> Bool? {
        guard let choice, choice.owner == guest else { return nil }
        return choice.automatic
    }

    private static func signedOutContext() throws -> Vault.CaptureContext {
        try Task.checkCancellation()
        guard try Vault.activeSession() == nil else {
            throw TranslateIssue(NSLocalizedString("Your account changed. Check who’s signed in before continuing.", tableName: "Account", comment: ""))
        }
        return try Vault.captureContext()
    }

    static func prepare(started: ContinuousClock.Instant = .now) async throws -> Self {
        let guest = try signedOutContext()
        let challenge: Challenge = try await LiveService.call("challenge")
        let attempt = Self(idleDeadline: started.advanced(by: .seconds(240)), nonce:challenge.nonce, guest:guest)
        try attempt.validate()
        return attempt
    }

    func waitForIdleExpiry() async -> Bool {
        do { try await ContinuousClock().sleep(until: idleDeadline) }
        catch { return false }
        return !Task.isCancelled
    }

    private func validate() throws {
        guard try Self.signedOutContext() == guest else {
            throw TranslateIssue(NSLocalizedString("Your account changed. Start sign-in again.", tableName: "Account", comment: ""))
        }
    }

    func exchange(code: String, isPresented: () -> Bool) async throws -> LiveSession {
        guard isPresented() else { throw CancellationError() }
        try validate()
        let grant: Grant = try await LiveService.call("sign-in", data:["code":code,"nonce":nonce])
        let session = LiveSession(token:grant.token,account:grant.account,host:LiveService.host)
        do {
            // No suspension between validating the profile and installing this login.
            guard isPresented() else { throw CancellationError() }
            try validate()
            try session.save()
            return session
        } catch {
            // Discard the unused remote token without signing out any newer login.
            if let active = try? Vault.activeSession(), active.token == grant.token { throw error }
            let _: [String:Bool]? = try? await LiveService.call("logout",token:grant.token)
            throw error
        }
    }
}

/// Highlighted text is an independent opt-in, even on a tap-only clipboard.
struct AutomaticSources: Equatable {
    let copies: Bool?
    let screenshots: Bool
    let selections: Bool

    // A proposed mode is shown in the disclosure, then saved only if the
    // user allows live replies. Existing account settings always take priority.
    let proposedMode: Bool?

    init(_ preferences: Preferences, proposing mode: Bool? = nil) {
        proposedMode = preferences.automaticReplies == nil &&
            preferences.automaticScreenshotsSince == nil && preferences.automaticSelections != true ? mode : nil
        copies = preferences.automaticReplies ?? proposedMode
        screenshots = copies == true && preferences.automaticScreenshotsSince != nil
        selections = preferences.automaticSelections == true
    }

    var description: String {
        var sources: [String] = []
        if copies == true { sources += [NSLocalizedString("new copies", tableName: "Account", comment: ""), NSLocalizedString("paused drafts in another language", tableName: "Account", comment: "")] }
        if screenshots { sources.append(NSLocalizedString("text from clear screenshots you share", tableName: "Account", comment: "")) }
        if selections { sources.append(NSLocalizedString("highlighted text in another language", tableName: "Account", comment: "")) }
        if sources.isEmpty {
            return copies == nil
                ? NSLocalizedString("Turn on AI help in Account to get automatic suggestions.", tableName: "Account", comment: "")
                : NSLocalizedString("Only text you ask the keyboard to use goes to OpenAI.", tableName: "Account", comment: "")
        }
        return String(format: NSLocalizedString("With live replies on, the keyboard can automatically send %@ to OpenAI. Turn off AI help in Account.", tableName: "Account", comment: ""),
                      sources.formatted(.list(type:.and)))
    }
}
