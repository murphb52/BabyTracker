import BabyTrackerDomain
import Foundation
import Security

/// Keeps API keys on this device only: they are not synced to iCloud or
/// restored onto another phone.
@MainActor
final class KeychainAssistantCredentialStore: AssistantCredentialStore {
    struct KeychainError: Error {
        let status: OSStatus
    }

    private let service: String

    init(service: String = "com.adappt.BabyTracker.assistant") {
        self.service = service
    }

    func loadAPIKey(for provider: AssistantProvider) -> String? {
        var query = baseQuery(for: provider)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func saveAPIKey(_ apiKey: String, for provider: AssistantProvider) throws {
        try removeAPIKey(for: provider)

        var query = baseQuery(for: provider)
        query[kSecValueData as String] = Data(apiKey.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func removeAPIKey(for provider: AssistantProvider) throws {
        let status = SecItemDelete(baseQuery(for: provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    private func baseQuery(for provider: AssistantProvider) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider),
        ]
    }

    private func account(for provider: AssistantProvider) -> String {
        switch provider {
        // The name Claude keys were saved under before there was a second provider.
        case .claude: "claude-api-key"
        case .openAI: "openai-api-key"
        }
    }
}
