import BabyTrackerDomain

/// Accepts any key except one containing "invalid", without any network call.
public struct PreviewAssistantKeyValidator: AssistantKeyValidating {
    public init() {}

    public func validate(apiKey: String, model: AssistantModelChoice) async throws {
        if apiKey.localizedCaseInsensitiveContains("invalid") {
            throw AssistantError.invalidAPIKey
        }
    }
}
