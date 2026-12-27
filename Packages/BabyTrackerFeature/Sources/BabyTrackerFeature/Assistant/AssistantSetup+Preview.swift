import BabyTrackerDomain

extension AssistantSetup {
    /// An in-memory setup for previews, tests and UI tests. Ready means Claude
    /// has a key and consent.
    public static func preview(isReady: Bool = false) -> AssistantSetup {
        preview(keys: isReady ? [.claude] : [], consented: isReady ? [.claude] : [])
    }

    public static func preview(
        keys: Set<AssistantProvider>,
        consented: Set<AssistantProvider>
    ) -> AssistantSetup {
        let preferenceStore = InMemoryAssistantPreferenceStore(
            consentVersions: Dictionary(uniqueKeysWithValues: consented.map { ($0, consentVersion) })
        )
        if keys == [.openAI] {
            preferenceStore.provider = .openAI
        }
        return AssistantSetup(
            credentialStore: InMemoryAssistantCredentialStore(
                apiKeys: Dictionary(uniqueKeysWithValues: keys.map { ($0, "test-key") })
            ),
            preferenceStore: preferenceStore,
            makeKeyValidator: { _ in PreviewAssistantKeyValidator() },
            assistant: PreviewChildDataAssistant()
        )
    }
}
