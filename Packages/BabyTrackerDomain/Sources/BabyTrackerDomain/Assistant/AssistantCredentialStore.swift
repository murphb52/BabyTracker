/// Keeps the caregiver's own API keys.
@MainActor
public protocol AssistantCredentialStore: AnyObject {
    func loadAPIKey(for provider: AssistantProvider) -> String?
    func saveAPIKey(_ apiKey: String, for provider: AssistantProvider) throws
    func removeAPIKey(for provider: AssistantProvider) throws
}
