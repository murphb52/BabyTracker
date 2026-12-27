/// For previews and tests.
@MainActor
public final class InMemoryAssistantCredentialStore: AssistantCredentialStore {
    private var apiKeys: [AssistantProvider: String]

    public init(apiKeys: [AssistantProvider: String] = [:]) {
        self.apiKeys = apiKeys
    }

    public func loadAPIKey(for provider: AssistantProvider) -> String? {
        apiKeys[provider]
    }

    public func saveAPIKey(_ apiKey: String, for provider: AssistantProvider) throws {
        apiKeys[provider] = apiKey
    }

    public func removeAPIKey(for provider: AssistantProvider) throws {
        apiKeys[provider] = nil
    }
}
