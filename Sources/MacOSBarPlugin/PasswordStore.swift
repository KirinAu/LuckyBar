import Foundation
import Security

/// Wi-Fi passwords the user chose to remember, kept in their login keychain.
enum PasswordStore {
    private static let service = "MacOSBarPlugin Wi-Fi"

    private static func query(_ ssid: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: ssid]
    }

    /// Checks for an entry without reading the secret, so macOS never needs to ask.
    static func hasPassword(for ssid: String) -> Bool {
        SecItemCopyMatching(query(ssid) as CFDictionary, nil) == errSecSuccess
    }

    static func password(for ssid: String) -> String? {
        var q = query(ssid)
        q[kSecReturnData] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ password: String, for ssid: String) -> Bool {
        let value = [kSecValueData: Data(password.utf8)] as [CFString: Any]
        let status = SecItemUpdate(query(ssid) as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query(ssid).merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
