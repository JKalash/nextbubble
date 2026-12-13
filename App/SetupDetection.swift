import UIKit

enum SetupStage: Int {
    case add, switching, sample, pasteHelp, permission, share, mode, signIn, done

    var number: Int {
        switch self {
        case .add: 1
        case .switching: 2
        case .sample, .pasteHelp: 3
        case .permission: 4
        case .share: 5
        case .mode, .signIn, .done: 6
        }
    }
}

/// A fresh installation cannot inherit setup receipts from a previous installation's
/// Keychain. Store only dates and the explicit confirmation, never a draft or capture.
@MainActor
struct SetupDetection: Equatable {
    var added = false
    var access = false
    var switched = false
    var pasted = false
    var allowed = false
    var shared = false
    var automatic: Bool?
    var signedIn = false
    var pendingDeletion = false
    var live = false
    var owner: Vault.CaptureContext?

    static var complete: Bool { current().firstUnfinished == .done }

    var firstUnfinished: SetupStage {
        if !added || !access { return .add }
        if !switched { return .switching }
        if !pasted { return .sample }
        if !allowed { return .permission }
        if !shared { return .share }
        if automatic == nil { return .mode }
        if !live { return .signIn }
        return .done
    }

    private static let store = UserDefaults.standard
    private static let prefix = "guidedSetup."
    private static let allowedKey = prefix + "allow"
    private static let switchedKey = prefix + "switched"
    private static let installKey = prefix + "started"
    private static let listedKey = prefix + "listed"
    private static let copiedKey = prefix + "copied"

    static func current(fieldOpened: Date? = nil) -> Self {
        var result = Self()
        if let owner = try? Vault.captureContext(),
           let preferences = try? owner.withCurrent({ try Vault.load() }) {
            result.owner = owner
            result.automatic = preferences.automaticReplies
            result.live = preferences.liveRepliesAvailable
            #if NEXTBUBBLE_HOSTED
            let session = LiveSession.current()
            result.signedIn = session != nil
            result.pendingDeletion = session?.pendingDeletion == true
            #endif
        }
        #if ONBOARDING_TESTS
        if let fixture = fixture {
            let reached = max(store.integer(forKey: fixtureKey), fixture)
            result.added = reached >= 1
            result.access = reached >= 2
            result.switched = reached >= 3
            result.pasted = reached >= 4
            result.allowed = reached >= 5
            result.shared = reached >= 6 || store.bool(forKey: fixtureKey + ".share")
            if reached >= 7 {
                result.live = true
                result.signedIn = true
                result.automatic = true
            }
            return result
        }
        #endif

        let started: Date
        if let date = store.object(forKey: installKey) as? Date {
            started = date
        } else {
            started = Date()
            store.set(started, forKey: installKey)
        }
        let check = KeyboardSetupCheck.load()
        let lastOpen = check.keyboardAvailableAt ?? Date.distantPast
        // UIKit exposes no public identifier property. Match only a complete bundle
        // identifier if present, never a language shared with other keyboards.
        let keyboardID = (Bundle.main.bundleIdentifier ?? "") + ".keyboard"
        let listed = UITextInputMode.activeInputModes.contains { mode in
            mode.description.components(separatedBy: CharacterSet.alphanumerics
                .union(CharacterSet(charactersIn: ".-")).inverted).contains(keyboardID)
        }
        let previouslyListed = store.bool(forKey: listedKey)
        if listed != previouslyListed {
            store.set(listed, forKey: listedKey)
            if !listed {
                // A re-added keyboard may have lost Full Access. Require a new
                // opening and paste test instead of trusting an old receipt.
                store.set(Date(), forKey: installKey)
                store.removeObject(forKey: switchedKey)
                store.removeObject(forKey: allowedKey)
                store.removeObject(forKey: copiedKey)
                return result
            }
        }
        // On systems that omit identifiers, opening the extension with Full
        // Access is independent positive evidence of an installed keyboard.
        result.added = listed || lastOpen >= started
        result.access = result.added && lastOpen >= started
        if result.access, let fieldOpened, lastOpen >= fieldOpened, !store.bool(forKey: switchedKey) {
            store.set(true, forKey: switchedKey)
        }
        result.switched = result.access && store.bool(forKey: switchedKey)
        if let copied = store.object(forKey: copiedKey) as? Date, copied >= started {
            result.pasted = [check.manualPasteAt, check.automaticPasteAt].compactMap { $0 }.contains { $0 >= copied }
        }
        result.allowed = result.pasted && store.bool(forKey: allowedKey)
        result.shared = (check.practiceShareAt ?? .distantPast) >= started
        return result
    }

    // Only on a deliberate tap, after the keyboard has read the tagged sample.
    // The test word stays in memory. A successful read never proves ongoing permission.
    static func checkOtherAppPaste() -> Bool {
        guard current().pasted else { return false }
        #if ONBOARDING_TESTS
        if fixture != nil {
            return ProcessInfo.processInfo.environment["SETUP_FIXTURE"] == "interactive"
        }
        #endif
        let board = UIPasteboard.general
        guard let word = board.string,
              !board.contains(pasteboardTypes: [KeyboardPracticeSample.marker]) else { return false }
        return isPracticeWord(word)
    }

    static func isPracticeWord(_ word: String) -> Bool {
        word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "popcorn"
    }

    static func confirmAllow() {
        // Settings cannot prove that the sample reached this keyboard.
        // Never carry an early confirmation into a later practice attempt.
        guard current().pasted else { return }
        #if ONBOARDING_TESTS
        if advanceFixture(to: 5) { return }
        #endif
        store.set(true, forKey: allowedKey)
    }

    static func copySample() {
        #if ONBOARDING_TESTS
        if advanceFixture(to: 4) { return }
        #endif
        let sample = KeyboardPracticeSample.cinema
        store.set(Date(), forKey: copiedKey)
        UIPasteboard.general.setItems([["public.utf8-plain-text": sample.message,
                                      KeyboardPracticeSample.marker: Data(sample.rawValue.utf8)]],
                                     options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
    }

    #if ONBOARDING_TESTS
    private static var fixtureKey: String {
        "test.setup." + (ProcessInfo.processInfo.environment["SETUP_TRIAL"] ?? "single")
    }
    private static var fixture: Int? {
        let map = ["missing":0, "added":1, "access":2, "switched":3, "paste":4,
                   "allowed":5, "shared":6, "ready":7, "interactive":0, "retryPaste":3]
        return map[ProcessInfo.processInfo.environment["SETUP_FIXTURE"] ?? ""]
    }
    static func advanceFixture(to value: Int) -> Bool {
        guard fixture != nil else { return false }
        let scenario = ProcessInfo.processInfo.environment["SETUP_FIXTURE"]
        if scenario == "retryPaste" && value == 4 && !store.bool(forKey: fixtureKey + ".attempted") {
            store.set(true, forKey: fixtureKey + ".attempted")
            return true
        }
        if scenario == "interactive" || scenario == "retryPaste" {
            if value == 6 {
                // A successful share proves nothing about earlier keyboard or paste steps.
                store.set(true, forKey: fixtureKey + ".share")
            } else {
                store.set(max(value, store.integer(forKey: fixtureKey)), forKey: fixtureKey)
            }
        }
        return true
    }
    #endif
}
