/// Keeps the caregiver's own API key.
@MainActor
public protocol AssistantCredentialStore: AnyObject {
    func loadAPIKey() -> String?
    func saveAPIKey(_ apiKey: String) throws
    func removeAPIKey() throws
}
