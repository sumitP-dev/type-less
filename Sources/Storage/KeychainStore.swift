import Foundation
import Security

/// Stores secrets (the API key) in the macOS Keychain, never in UserDefaults.
/// The key is read from the Keychain once per launch and then kept in memory, so macOS
/// doesn't have to check access on every dictation.
enum KeychainStore {
    static let service = "app.typeless.apikey"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: String?] = [:]

    static func read(account: String = "default") -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[account] { return cached }
        let value = readFromKeychain(account: account)
        cache[account] = .some(value)
        return value
    }

    private static func readFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    @discardableResult
    static func save(_ value: String, account: String = "default") -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return delete(account: account) }
        defer { setCache(trimmed, account: account) }

        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let data = Data(trimmed.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        if status != errSecItemNotFound {
            // The entry may belong to an earlier build signed differently, which this build can't update.
            // Replace it with a fresh entry owned by this build.
            SecItemDelete(base as CFDictionary)
        }

        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(account: String = "default") -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        setCache(nil, account: account)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Earlier versions kept one key under "default". Move it to the given provider's slot, once.
    static func migrateLegacyKey(to account: String) {
        guard account != "default", read(account: account) == nil, let legacy = read(account: "default") else { return }
        if save(legacy, account: account) { delete(account: "default") }
    }

    private static func setCache(_ value: String?, account: String) {
        lock.lock()
        cache[account] = .some(value)
        lock.unlock()
    }
}
