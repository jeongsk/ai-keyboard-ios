import Foundation
import Security

/// OpenRouter API 키를 키체인에만 둔다. 키 값은 로그나 UserDefaults에 남기지 않는다.
enum KeychainStore {
    private static let service = "openrouter"
    private static let account = "openrouter"
    private static let accessGroup = "group.com.anpigon.aikeyboard"

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: accessGroup,
            kSecAttrSynchronizable as String: false,
        ]
    }

    static func readOpenRouterKey() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    /// 저장 성공 여부를 OSStatus로 돌려준다.
    @discardableResult
    static func saveOpenRouterKey(_ key: String) -> OSStatus {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        guard status == errSecItemNotFound else { return status }

        var item = query
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = data
        return SecItemAdd(item as CFDictionary, nil)
    }

    @discardableResult
    static func deleteOpenRouterKey() -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}
