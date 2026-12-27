/// For previews and tests.
@MainActor
public final class InMemoryAssistantPreferenceStore: AssistantPreferenceStore {
    public var provider = AssistantProvider.claude
    public var modelChoice = AssistantModelChoice.mostCapable
    public var includesNotes = true
    public var isEnabled = true
    private var consentVersions: [AssistantProvider: Int]

    public init(consentVersions: [AssistantProvider: Int] = [:]) {
        self.consentVersions = consentVersions
    }

    public func acceptedConsentVersion(for provider: AssistantProvider) -> Int? {
        consentVersions[provider]
    }

    public func setAcceptedConsentVersion(_ version: Int?, for provider: AssistantProvider) {
        consentVersions[provider] = version
    }

    public func removeAll() {
        provider = .claude
        modelChoice = .mostCapable
        includesNotes = true
        isEnabled = true
        consentVersions = [:]
    }
}
