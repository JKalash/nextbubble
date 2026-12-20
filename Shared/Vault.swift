import Foundation
import Security
import CryptoKit

/// Device-only checks of past keyboard activity. Only dates are stored, never message text.
struct KeyboardSetupCheck: Equatable {
    private static let service = "NextBubble Setup Check"
    private static let keyboardAccount = "keyboard-with-full-access"
    private static let pasteAccount = "automatic-sample-paste"
    private static let manualAccount = "manual-sample-paste"

    private static let shareAccount = "practice-share"
    var practiceShareAt: Date?
    var keyboardAvailableAt: Date?
    var automaticPasteAt: Date?
    var manualPasteAt: Date?
    var isVerified: Bool { keyboardAvailableAt != nil }

    func checkedSample(automatic: Bool) -> Bool {
        isVerified && (automatic ? automaticPasteAt : manualPasteAt) != nil
    }

    static func load() -> Self {
        Self(practiceShareAt: try? Vault.load(Date.self, account: shareAccount, service: service),
             keyboardAvailableAt: try? Vault.load(Date.self, account: keyboardAccount, service: service),
             automaticPasteAt: try? Vault.load(Date.self, account: pasteAccount, service: service),
             manualPasteAt: try? Vault.load(Date.self, account: manualAccount, service: service))
    }

    static func recordPracticeShare() throws {
        try Vault.save(Date(), account: shareAccount, service: service)
    }

    static func recordKeyboardAvailable() {
        try? Vault.save(Date(), account: keyboardAccount, service: service)
    }

    static func recordSamplePaste(automatic: Bool) {
        try? Vault.save(Date(), account: automatic ? pasteAccount : manualAccount, service: service)
    }

    static func invalidateAutomaticSample() {
        try? Vault.remove(account: pasteAccount, service: service)
    }
}

/// Device-only Keychain storage shared by the app and the keyboard.
enum Vault {
    private static let settingsAccount = "configuration"
    private static let defaultService = "Smart Translate"

    // A cross-process lock serializes migration, updates and erasure. Never wait
    // on a suspended keyboard. If the protected file is locked, fail closed.
    static func withPrintFile<T>(scope: String? = nil, _ action: (URL) throws -> T) throws -> T {
        #if NEXTBUBBLE_HOSTED
        let namespace = try scope ?? currentScope()
        #else
        let namespace = "personal"
        #endif
        let root: URL
        #if os(iOS) && !targetEnvironment(simulator)
        guard let group = Bundle.main.object(forInfoDictionaryKey:"NextBubbleAppGroup") as? String,
              group.hasPrefix("group."), let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier:group) else { throw CocoaError(.fileReadNoPermission) }
        root = container
        #else
        // Unsigned tests have no shared app group. Isolate their data by test host.
        root = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,
                                            appropriateFor:nil,create:true)
        #endif
        let name = SHA256.hash(data:Data(namespace.utf8)).map { String(format:"%02x",$0) }.joined()
        return try protectedProfile(in:root,name:name,action)
    }

    static func protectedProfile<T>(in root: URL, name: String, _ action: (URL) throws -> T) throws -> T {
        var directory = root.appendingPathComponent("Bubbleprints",isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        var settings = URLResourceValues()
        settings.isExcludedFromBackup = true
        try directory.setResourceValues(settings)
        let lock = directory.appendingPathComponent(name + ".lock")
        let descriptor = open(lock.path,O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC,0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(descriptor) }
        return try action(directory.appendingPathComponent(name + ".json"))
    }

    private static func query(service: String, account: String? = nil) throws -> [String: Any] {
        #if NEXTBUBBLE_HOSTED
        if personalServices.contains(service) || service == checkoutService {
            let scope = try currentScope()
            return try rawQuery(service: scope + service, account: account)
        }
        #endif
        return try rawQuery(service: service, account: account)
    }

    private static func rawQuery(service: String, account: String? = nil) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "TranslateAccessGroup") as? String,
              !group.isEmpty else { throw TranslateIssue("Missing shared Keychain configuration.") }
        var attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: group,
            kSecAttrService as String: service
        ]
        if let account { attributes[kSecAttrAccount as String] = account }
        return attributes
    }

    static func load() throws -> Preferences {
        try load(Preferences.self, account: settingsAccount) ?? Preferences()
    }

    static func save(_ value: Preferences) throws {
        try save(value, account: settingsAccount)
    }

    /// Returns nil when nothing is stored yet.
    static func load<T: Decodable>(_ type: T.Type, account: String, service: String = defaultService) throws -> T? {
        var request = try query(service: service, account: account)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = item as? Data else { throw issue(status) }
        return try JSONDecoder().decode(T.self, from: bytes)
    }

    static func save<T: Encodable>(_ value: T, account: String, service: String = defaultService) throws {
        let request = try query(service: service, account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = request.merging(attributes) { _, new in new }
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw issue(added) }
        } else if status != errSecSuccess { throw issue(status) }
    }

    static func loadRevisioned<T: Decodable>(_ type: T.Type, account: String,
                                            service: String) throws -> (value: T, revision: Data)? {
        var request = try query(service: service, account: account)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnAttributes as String] = true
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw issue(status) }
        guard let attributes = item as? [String: Any],
              let bytes = attributes[kSecValueData as String] as? Data,
              let revision = attributes[kSecAttrGeneric as String] as? Data else {
            throw TranslateIssue("Couldn’t read this saved chat.")
        }
        return (try JSONDecoder().decode(T.self, from: bytes), revision)
    }

    static func insertRevisioned<T: Encodable>(_ value: T, account: String, service: String) throws -> Bool {
        var item = try query(service: service, account: account)
        item[kSecValueData as String] = try JSONEncoder().encode(value)
        item[kSecAttrGeneric as String] = Data(UUID().uuidString.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem { return false }
        guard status == errSecSuccess else { throw issue(status) }
        return true
    }

    static func replaceRevisioned<T: Encodable>(_ value: T, account: String,
                                                service: String, revision: Data) throws -> Bool {
        try replaceReturningRevision(value, account: account, service: service, revision: revision) != nil
    }

    /// Return the revision written by this update. A follow-up read could
    /// accidentally grant permission to replace another extension's newer value.
    static func replaceReturningRevision<T: Encodable>(_ value: T, account: String,
                                                       service: String, revision: Data) throws -> Data? {
        var request = try query(service: service, account: account)
        request[kSecAttrGeneric as String] = revision
        let next = Data(UUID().uuidString.utf8)
        let replacement: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrGeneric as String: next
        ]
        let status = SecItemUpdate(request as CFDictionary, replacement as CFDictionary)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw issue(status) }
        return next
    }

    static func accounts(service: String) throws -> [String] {
        try accounts(matching: query(service: service))
    }

    private static func accounts(matching attributes: [String: Any]) throws -> [String] {
        var request = attributes
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        request[kSecReturnAttributes as String] = true
        var items: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let attributes = items as? [[String: Any]] else { throw issue(status) }
        return attributes.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    /// Match the exact version in the delete itself. A keyboard update
    /// between the companion’s read and delete must win.
    static func removeRevisioned(account: String, service: String, revision: Data) throws -> Bool {
        var request = try query(service: service, account: account)
        request[kSecAttrGeneric as String] = revision
        let status = SecItemDelete(request as CFDictionary)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw issue(status) }
        return true
    }

    static func remove(account: String, service: String) throws {
        let request = try query(service: service, account: account)
        let status = SecItemDelete(request as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw issue(status) }
    }

    private static func issue(_ status: OSStatus) -> TranslateIssue {
        TranslateIssue("Couldn’t open shared settings (\(status)). Unlock the device and check the signing team and Keychain Sharing on both targets.")
    }
}


#if NEXTBUBBLE_HOSTED
// The app, keyboard and Share extension interpret exactly the same item. A
// damaged credential can never silently select a previous user's storage.
struct Allowance: Codable, Equatable {
    let reply: Int
    let guidance: Int
    let translation: Int
}

struct LivePlan: Codable {
    enum Plan: String, Codable { case weekly, monthly, annual }
    enum Period: String, Codable { case trial, paid, grace }
    let plan: Plan
    let period: Period
    let renews: Bool?
    let expiresAt: Date
    // Older cached sessions have only a period end. That cannot establish
    // when the server last verified access after refunds and transfers.
    var verifiedUntil: Date? = nil
}

struct LiveAccount: Codable {
    // Rotates on deletion and recreation. Never key chats by a purchase token.
    let accountID: UUID
    var appAccountToken: UUID? = nil
    let paid: Bool
    let productID: String?
    let remaining: Allowance
    // Older sessions predate the distinction between held and spent uses.
    var held: Allowance? = nil
    let cap: Allowance
    let plus: Allowance
    let expires: Date
    let reset: Date
    // Older sessions and non-pilot services omit both fields.
    var pilotEligible: Bool? = nil
    var testerUntil: Date? = nil
    // Preserve the server snapshot when an extension updates the shared session.
    // Only the purchase QA companion contains a billing SDK.
    var billingCustomerID: UUID? = nil
    var billingVerificationPending: Bool? = nil
    var revenueCat: LivePlan? = nil
    // Omitted by the free pilot and legacy services. Never infer subscription
    // policy from remaining counts or an exhausted allowance.
    var proRequired: Bool? = nil
    var requiresPro: Bool { proRequired == true && !paid }

    var planDeadline: Date? {
        guard paid, billingCustomerID != nil, billingVerificationPending != true,
              let plan = revenueCat, let verifiedUntil = plan.verifiedUntil else { return nil }
        return min(verifiedUntil, plan.expiresAt, expires)
    }

    // Only the service can grant access. This check can only retire a stale
    // presentation or prevent it from clearing a pending checkout.
    func needsPlanRefresh(at now: Date = Date()) -> Bool {
        guard revenueCat != nil || (paid && billingCustomerID != nil) else { return false }
        return (planDeadline ?? .distantPast) <= now
    }
}

struct LiveSession: Codable {
    let token: String
    var account: LiveAccount
    let host: String
    var consent = false
    var consentID: UUID?
    // Local to this login. Older Keychain records have no pending request.
    var pendingDeletion: Bool?
}

extension Vault {
    static let sessionService = "NextBubble Hosted"
    static let sessionAccount = "session-v2"
    static let host = Bundle.main.object(forInfoDictionaryKey: "NBSERVICE_HOST") as? String ?? ""
    private static let offlineScope = "NextBubble v2 offline "
    private static let epochAccount = "capture-epoch"
    @TaskLocal private static var pinned: CaptureContext?
    // Checkout state belongs to this profile but is independent of its
    // conversations. Local chat erasure must leave approval requests intact.
    static let checkoutService = "NextBubble Checkout"
    private static let personalServices = [
        defaultService, "Smart Translate Saved Chats", "Smart Translate Captures",
        "Smart Translate Voice", "NextBubble Local Diagnostics", "NextBubble Typing Style"
    ]

    private static func digest(_ text: String) -> Data {
        Data(SHA256.hash(data: Data(text.utf8)))
    }

    private static func scope(host: String, id: UUID) -> String {
        let owner = digest(host + "/" + id.uuidString).base64EncodedString()
        return "NextBubble v2 " + owner + " "
    }

    static func activeSession() throws -> LiveSession? {
        guard let session = try load(LiveSession.self, account: sessionAccount, service: sessionService),
              session.account.expires > Date(), !host.isEmpty, session.host == host else { return nil }
        return session
    }

    private static func currentScope() throws -> String {
        if let pinned {
            try pinned.validate()
            return pinned.owner
        }
        guard let active = try activeSession() else { return offlineScope }
        return scope(host: active.host, id: active.account.accountID)
    }

    // Snapshot before loading a photo or running OCR. Recheck at handoff and
    // bind every synchronous read/write to the original profile, even if the
    // app or extension switches users during a multi-step Keychain operation.
    struct CaptureContext: Equatable, Sendable {
        fileprivate let owner: String
        fileprivate let fingerprint: Data?
        fileprivate let epoch: UUID?
        var practiceEpoch: UUID? { epoch }
        let consent: Bool
        fileprivate let consentID: UUID?
        var hasLogin: Bool { fingerprint != nil }

        // Only used to validate the result of an explicit consent change.
        // Every subsequent operation still requires the exact grant.
        func sameSession(as other: Self) -> Bool {
            owner == other.owner && epoch == other.epoch && fingerprint == other.fingerprint
        }

        // A keyboard or share extension can invalidate a login while the app
        // stays active. Keep periodic Keychain reads off the main actor.
        nonisolated func waitForChange() async throws {
            while true {
                try await Task.sleep(for: .seconds(1))
                if (try? Vault.captureContext()) != self { return }
            }
        }

        fileprivate func validate() throws {
            guard self == (try Vault.captureContext()) else {
                throw TranslateIssue("Your account changed. Choose the conversation again.")
            }
        }

        func withCurrent<Result>(_ action: () throws -> Result) throws -> Result {
            try validate()
            let result = try Vault.$pinned.withValue(self, operation: action)
            try validate()
            return result
        }
    }

    static func captureContext() throws -> CaptureContext {
        let session = try activeSession()
        let owner = session.map { scope(host: $0.host, id: $0.account.accountID) } ?? offlineScope
        let epoch = try load(UUID.self, account: epochAccount, service: sessionService)
        return CaptureContext(owner:owner, fingerprint:session.map { digest($0.token) },
                              epoch:epoch, consent:session?.consent == true, consentID:session?.consentID)
    }

    private static func invalidatePendingCaptures() throws {
        try save(UUID(), account: epochAccount, service: sessionService)
    }

    // Match the exact grant as well as the login. A delayed allowance refresh
    // must not restore withdrawn permission, even if the account is unchanged.
    private static func sessionMark(_ session: LiveSession) -> Data {
        digest(session.token + "/" + (session.consentID?.uuidString ?? "initial"))
    }

    static func putSession(_ value: LiveSession, replacing previous: LiveSession?) throws {
        var request = try rawQuery(service: sessionService, account: sessionAccount)
        let mark = sessionMark(value)
        if let previous { request[kSecAttrGeneric as String] = sessionMark(previous) }
        else { try invalidatePendingCaptures() }
        let changes: [String:Any] = [
            kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrGeneric as String: mark,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(request as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound && previous == nil {
            let item = request.merging(changes) { _, value in value }
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw issue(added) }
        } else if status == errSecItemNotFound {
            throw TranslateIssue("Your session changed. Sign in again.")
        } else if status != errSecSuccess { throw issue(status) }

        // A guest may already have chosen the language to read explanations in.
        // Never overwrite an existing account's preference or interrupt sign-in.
        if previous == nil, value.host == host,
           let guest = try? load(Preferences.self, account: settingsAccount, service: offlineScope + defaultService),
           let initial = guest.newProfileLanguage {
            let service = scope(host: value.host, id: value.account.accountID) + defaultService
            _ = try? insertRevisioned(initial, account: settingsAccount, service: service)
        }
    }

    static func removeSession(token: String) throws {
        var request = try rawQuery(service: sessionService, account: sessionAccount)
        guard let current = try load(LiveSession.self, account: sessionAccount, service: sessionService),
              current.token == token else { return }
        request[kSecAttrGeneric as String] = sessionMark(current)
        try removeItems(request)
        if try load(LiveSession.self, account: sessionAccount, service: sessionService)?.token == token {
            throw TranslateIssue("Your session changed. Try signing out again.")
        }
    }

    // Pin both the read and write to the authorizing account, even if a different
    // process changes the active profile before the write reaches the Keychain.
    static func resetAutomaticBaseline(for session: LiveSession, version: Int, now: Date, automatic: Bool?) throws {
        let name = scope(host: session.host, id: session.account.accountID) + defaultService
        var settings = try load(Preferences.self, account: settingsAccount, service: name) ?? Preferences()
        if settings.automaticReplies == nil {
            guard let automatic else { throw TranslateIssue("Choose when to suggest replies for this account.") }
            settings.setAutomaticReplies(automatic, pasteboardVersion: version)
        }
        if settings.suggestsRepliesAutomatically { settings.clipboardOptInChangeCount = version }
        if settings.automaticScreenshotsSince != nil { settings.automaticScreenshotsSince = now }
        try save(settings, account: settingsAccount, service: name)
    }

    private static func removeItems(_ request: [String:Any]) throws {
        let status = SecItemDelete(request as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw issue(status) }
    }

    // Removes only the one-use Maya agreement receipt from guest storage.
    static func removePracticeReceipt(account: String) throws {
        try removeItems(rawQuery(service: offlineScope + defaultService, account: account))
    }

    // Pin the owner before the first deletion. Never look up the active user
    // midway through a multi-item cleanup. Corrupt records are removable too.
    static func eraseOfflineData() throws { try erase(scope: offlineScope) }

    static func eraseAccountData(host: String, id: UUID) throws {
        try erase(scope: scope(host: host, id: id))
    }

    static func eraseCheckout(host: String, id: UUID) throws {
        try removeItems(rawQuery(service: scope(host: host, id: id) + checkoutService))
    }

    private static func erase(scope: String) throws {
        try invalidatePendingCaptures()
        let requests = try personalServices.map { try rawQuery(service: scope + $0) }
        try withPrintFile(scope:scope) { file in
            for request in requests { try removeItems(request) }
            do { try FileManager.default.removeItem(at:file) }
            catch CocoaError.fileNoSuchFile { }
        }
        for request in requests where !(try accounts(matching: request)).isEmpty {
            throw TranslateIssue("New data arrived during cleanup. Try erasing again.")
        }
    }

    // Earlier hosted builds mixed every user's records. Their owner cannot be
    // established, so never expose or migrate these rows into any profile.
    static func hasUnassignedData() throws -> Bool {
        for name in personalServices where !(try accounts(matching: rawQuery(service: name))).isEmpty {
            return true
        }
        return try accounts(service: sessionService).contains("session-v1")
    }

    static func eraseUnassignedData() throws {
        try erase(scope: "")
        try remove(account: "session-v1", service: sessionService)
    }
}
#else
extension Vault {
    struct CaptureContext: Equatable, Sendable {
        func sameSession(as other: Self) -> Bool { self == other }
        func withCurrent<Result>(_ action: () throws -> Result) throws -> Result { try action() }
    }

    static func captureContext() throws -> CaptureContext { CaptureContext() }
}
#endif

/// Guidance only. The keyboard still checks current Full Access, account
/// and consent separately before reading or requesting any suggestions.
enum CaptureReadiness {
    case signedOut, needsKeyboard, needsConnection, ready

    static func check(_ context: Vault.CaptureContext) -> Self {
        #if NEXTBUBBLE_HOSTED
        guard context.fingerprint != nil else { return .signedOut }
        #endif
        guard KeyboardSetupCheck.load().isVerified else { return .needsKeyboard }
        #if NEXTBUBBLE_HOSTED
        guard context.consent else { return .needsConnection }
        #else
        guard (try? Vault.load().apiKey.isEmpty) == false else { return .needsConnection }
        #endif
        return .ready
    }
}

extension Vault.CaptureContext {
    func updateSuggestions(_ update: (inout Preferences) -> Void) throws -> Preferences {
        try withCurrent {
            var prefs = try Vault.load()
            update(&prefs)
            try Vault.save(prefs)
            return prefs
        }
    }
}
