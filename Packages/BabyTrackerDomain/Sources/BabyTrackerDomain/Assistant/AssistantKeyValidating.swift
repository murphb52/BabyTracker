/// Checks that an API key works before it is saved.
public protocol AssistantKeyValidating: Sendable {
    func validate(apiKey: String, model: AssistantModelChoice) async throws
}
