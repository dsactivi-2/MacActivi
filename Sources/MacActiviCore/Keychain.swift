import Foundation
import Security

/// API keys live in the login keychain, never in the settings file.
public enum Keychain {
    public static let service = "io.activi.macactivi.keys"

    private static func query(_ account: String, service: String = service) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    public static func read(_ account: String, service: String = service) -> String {
        var query = query(account, service: service)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// An empty value removes the key.
    public static func write(_ value: String, account: String) throws {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var status: OSStatus
        if value.isEmpty {
            status = SecItemDelete(query(account) as CFDictionary)
            if status == errSecItemNotFound { status = errSecSuccess }
        } else {
            let data = [kSecValueData: Data(value.utf8)] as CFDictionary
            status = SecItemUpdate(query(account) as CFDictionary, data)
            if status == errSecItemNotFound {
                let item = query(account).merging([kSecValueData: Data(value.utf8)]) { $1 }
                status = SecItemAdd(item as CFDictionary, nil)
            }
        }
        guard status == errSecSuccess else {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "Fehler \(status)"
            throw ModelError("Der Schlüsselbund hat abgelehnt: \(reason)")
        }
    }
}
