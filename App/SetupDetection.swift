import UIKit

enum SetupStage: Int {
    case add, switching, sample, pasteHelp, permission, share, mode, signIn, done

    var number: Int {
        switch self {
        case .add: 1
        case .switching: 2
        case .sample, .pasteHelp, .permission: 3
        case .share, .mode, .signIn, .done: 4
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
    var crossAppPaste = false
    var allowed = false
    var shared = false
    var automatic: Bool?
    var canOfferAll = false
    var signedIn = false
    var pendingDeletion = false
    var live = false
    var owner: Vault.CaptureContext?

    static var complete: Bool { current().firstUnfinished == .done }

    var firstUnfinished: SetupStage {
        if !added || !access { return .add }
        if !switched { return .switching }
        if !allowed { return pasted || crossAppPaste ? .permission : .sample }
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
    private static let crossAppKey = prefix + "externalPaste"
    private static let copiedKey = prefix + "copied"

    static func current(fieldOpened: Date? = nil) -> Self {
        var result = Self()
        if let owner = try? Vault.captureContext(),
           let preferences = try? owner.withCurrent({ try Vault.load() }) {
            result.owner = owner
            result.automatic = preferences.automaticReplies
            result.canOfferAll = preferences.automaticReplies == nil && preferences.automaticSelections == nil
                && preferences.automaticScreenshotsSince == nil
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
            result.crossAppPaste = reached >= 5 || store.bool(forKey: fixtureKey + ".crossApp")
            result.allowed = reached >= 5
            result.shared = reached >= 6 || store.bool(forKey: fixtureKey + ".share")
            if reached >= 7 {
                result.live = true
                result.signedIn = true
                result.automatic = true
                result.canOfferAll = false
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
                store.removeObject(forKey: crossAppKey)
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
        result.crossAppPaste = (store.object(forKey: crossAppKey) as? Date ?? .distantPast) >= started
        // Honor an earlier installation's completed exercise only if its
        // tagged receipt still belongs to this installation.
        result.allowed = (result.crossAppPaste || result.pasted) && store.bool(forKey: allowedKey)
        result.shared = (check.practiceShareAt ?? .distantPast) >= started
        return result
    }

    // Check an external copy on a deliberate tap. The optional tagged
    // keyboard exercise can never substitute for this check.
    static func checkOtherAppPaste() -> Bool {
        // The companion can request paste independently of the keyboard receipt.
        _ = current() // Anchor the installation date before recording a first copy.
        #if ONBOARDING_TESTS
        if fixture != nil {
            return current().switched && ProcessInfo.processInfo.environment["SETUP_FIXTURE"] != "paste" && recordPracticeWord("popcorn")
        }
        #endif
        let board = UIPasteboard.general
        guard let word = board.string,
              !board.contains(pasteboardTypes: [KeyboardPracticeSample.marker]) else { return false }
        return recordPracticeWord(word)
    }

    static func recordPracticeWord(_ word: String) -> Bool {
        guard word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "popcorn" else { return false }
        #if ONBOARDING_TESTS
        if fixture != nil {
            store.set(true, forKey: fixtureKey + ".crossApp")
            return true
        }
        #endif
        store.set(Date(), forKey: crossAppKey)
        return true
    }

    static func confirmAllow() {
        // A successful paste and a Settings visit are separate evidence.
        // Only a user confirmation establishes the latter.
        let state = current()
        guard state.crossAppPaste else { return }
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
