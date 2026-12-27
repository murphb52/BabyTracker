/// For previews and tests.
@MainActor
public final class InMemoryAssistantCredentialStore: AssistantCredentialStore {
    private var apiKey: String?

    public init(apiKey: String? = nil) {
        self.apiKey = apiKey
    }

    public func loadAPIKey() -> String? {
        apiKey
    }

    public func saveAPIKey(_ apiKey: String) throws {
        self.apiKey = apiKey
    }

    public func removeAPIKey() throws {
        apiKey = nil
    }
}
