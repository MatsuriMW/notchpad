import Foundation
import Security
#if canImport(NotchPadCore)
import NotchPadCore
#endif

/// Stores X OAuth 1.0a credentials strictly in the macOS Keychain — never in `config.json` or logs.
enum XKeychainStore {
    private static let service = "io.github.jianing1117.notchpad.x-oauth1"

    private struct StoredBlob: Codable {
        let consumerKey: String
        let consumerSecret: String
        let accessToken: String
        let accessTokenSecret: String
    }

    static func load(accountID: String) -> XOAuth1Credentials {
        guard !accountID.isEmpty else { return XOAuth1Credentials() }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let blob = try? JSONDecoder().decode(StoredBlob.self, from: data)
        else {
            return XOAuth1Credentials()
        }
        return XOAuth1Credentials(
            consumerKey: blob.consumerKey,
            consumerSecret: blob.consumerSecret,
            accessToken: blob.accessToken,
            accessTokenSecret: blob.accessTokenSecret
        )
    }

    @discardableResult
    static func save(_ credentials: XOAuth1Credentials, accountID: String) -> Bool {
        guard !accountID.isEmpty else { return false }
        let blob = StoredBlob(
            consumerKey: credentials.consumerKey.trimmingCharacters(in: .whitespacesAndNewlines),
            consumerSecret: credentials.consumerSecret.trimmingCharacters(in: .whitespacesAndNewlines),
            accessToken: credentials.accessToken.trimmingCharacters(in: .whitespacesAndNewlines),
            accessTokenSecret: credentials.accessTokenSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        guard let data = try? JSONEncoder().encode(blob) else { return false }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        guard updateStatus == errSecItemNotFound else {
            return false
        }
        var addQuery = baseQuery
        addQuery.merge(attributes, uniquingKeysWith: { _, new in new })
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    static func delete(accountID: String) {
        guard !accountID.isEmpty else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
