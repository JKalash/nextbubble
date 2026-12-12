import Foundation
import Security

/// Device-only receipts from keyboard setup. Neither receipt contains message text.
struct KeyboardSetupCheck: Equatable {
    static let sampleMessage = "Still up for coffee tomorrow?"
    private static let service = "NextBubble Setup Check"
    private static let keyboardAccount = "keyboard-with-full-access"
    private static let pasteAccount = "automatic-sample-paste"

    var keyboardAvailableAt: Date?
    var automaticPasteAt: Date?
    var isVerified: Bool { keyboardAvailableAt != nil }

    static func load() -> Self {
        Self(keyboardAvailableAt: try? Vault.load(Date.self, account: keyboardAccount, service: service),
             automaticPasteAt: try? Vault.load(Date.self, account: pasteAccount, service: service))
    }

    static func recordKeyboardAvailable() {
        try? Vault.save(Date(), account: keyboardAccount, service: service)
    }

    static func recordAutomaticSamplePaste() {
        try? Vault.save(Date(), account: pasteAccount, service: service)
    }
}

/// Device-only Keychain storage shared by the app and the keyboard.
enum Vault {
    private static let settingsAccount = "configuration"
    private static let defaultService = "Smart Translate"

    private static func query(service: String, account: String? = nil) throws -> [String: Any] {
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
        var request = try query(service: service, account: account)
        request[kSecAttrGeneric as String] = revision
        let replacement: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrGeneric as String: Data(UUID().uuidString.utf8)
        ]
        let status = SecItemUpdate(request as CFDictionary, replacement as CFDictionary)
        if status == errSecItemNotFound { return false }
        guard status == errSecSuccess else { throw issue(status) }
        return true
    }

    static func accounts(service: String) throws -> [String] {
        var request = try query(service: service)
        request[kSecMatchLimit as String] = kSecMatchLimitAll
        request[kSecReturnAttributes as String] = true
        var items: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let attributes = items as? [[String: Any]] else { throw issue(status) }
        return attributes.compactMap { $0[kSecAttrAccount as String] as? String }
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
