/// For previews and tests.
@MainActor
public final class InMemoryAssistantPreferenceStore: AssistantPreferenceStore {
    public var modelChoice = AssistantModelChoice.mostCapable
    public var includesNotes = true
    public var isEnabled = true
    public var acceptedConsentVersion: Int?

    public init(acceptedConsentVersion: Int? = nil) {
        self.acceptedConsentVersion = acceptedConsentVersion
    }

    public func removeAll() {
        modelChoice = .mostCapable
        includesNotes = true
        isEnabled = true
        acceptedConsentVersion = nil
    }
}
