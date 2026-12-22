//
//  BrandfetchKeyStore.swift
//  Payables
//

import Foundation
import Security

// MARK: - Keychain API Key Storage

public nonisolated enum BrandfetchKeyStore {
    private static let service = "com.app.payables.brandfetch"
    private static let account = "api_key"
    private static let fallbackDefaultsKey = "brandfetch_custom_api_key_fallback"
    private static let hasKeyFlagKey = "brandfetch_has_custom_api_key"

    /// Optional built-in key from Info.plist (`BRANDFETCH_API_KEY`) if supplied at build time.
    public static var builtInApiKey: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BRANDFETCH_API_KEY") as? String
        return BrandfetchService.sanitizeApiKey(raw)
    }

    public static var hasBuiltInKey: Bool {
        !builtInApiKey.isEmpty
    }

    public static func loadCustomApiKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess,
           let data = result as? Data,
           let key = String(data: data, encoding: .utf8) {
            let sanitized = BrandfetchService.sanitizeApiKey(key)
            if !sanitized.isEmpty {
                return sanitized
            }
        }
        #if DEBUG
        // Fallback for unsigned Simulator builds where Keychain returns errSecMissingEntitlement (-34018)
        let fallback = UserDefaults.standard.string(forKey: fallbackDefaultsKey)
        return BrandfetchService.sanitizeApiKey(fallback)
        #else
        return ""
        #endif
    }

    public static func saveCustomApiKey(_ rawKey: String) {
        let sanitized = BrandfetchService.sanitizeApiKey(rawKey)
        if sanitized.isEmpty {
            deleteCustomApiKey()
            return
        }

        guard let data = sanitized.data(using: .utf8) else { return }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        if status == errSecSuccess {
            // Keychain succeeded; remove any plaintext fallback copy
            UserDefaults.standard.removeObject(forKey: fallbackDefaultsKey)
            UserDefaults.standard.set(true, forKey: hasKeyFlagKey)
        } else {
            #if DEBUG
            // Keychain unavailable (e.g. unsigned simulator build without keychain entitlement)
            UserDefaults.standard.set(sanitized, forKey: fallbackDefaultsKey)
            UserDefaults.standard.set(true, forKey: hasKeyFlagKey)
            #else
            UserDefaults.standard.set(false, forKey: hasKeyFlagKey)
            #endif
        }
    }

    public static func deleteCustomApiKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: fallbackDefaultsKey)
        UserDefaults.standard.set(false, forKey: hasKeyFlagKey)
    }

    public static var effectiveApiKey: String {
        let custom = loadCustomApiKey()
        return custom.isEmpty ? builtInApiKey : custom
    }

    public static var isConfigured: Bool {
        !effectiveApiKey.isEmpty
    }
}

