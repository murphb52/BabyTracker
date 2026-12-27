import BabyTrackerDomain

extension AssistantSetup {
    /// An in-memory setup for previews, tests and UI tests.
    public static func preview(isReady: Bool = false) -> AssistantSetup {
        AssistantSetup(
            credentialStore: InMemoryAssistantCredentialStore(apiKey: isReady ? "test-key" : nil),
            preferenceStore: InMemoryAssistantPreferenceStore(
                acceptedConsentVersion: isReady ? consentVersion : nil
            ),
            keyValidator: PreviewAssistantKeyValidator(),
            assistant: PreviewChildDataAssistant()
        )
    }
}
