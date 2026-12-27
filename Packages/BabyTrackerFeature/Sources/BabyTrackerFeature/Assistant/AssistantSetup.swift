import BabyTrackerDomain
import Observation

/// Whether the assistant is set up, and the caregiver's choices about it.
/// Screens observe this so they update as soon as a key or consent changes.
@MainActor
@Observable
public final class AssistantSetup {
    /// Raise this when what is sent changes, so caregivers are asked again.
    public static let consentVersion = 1

    public private(set) var hasAPIKey = false
    public private(set) var hasConsent = false
    public private(set) var isEnabled = true
    public private(set) var modelChoice = AssistantModelChoice.mostCapable
    public private(set) var includesNotes = true

    @ObservationIgnored let assistant: any ChildDataAssistant
    @ObservationIgnored private let credentialStore: any AssistantCredentialStore
    @ObservationIgnored private let preferenceStore: any AssistantPreferenceStore
    @ObservationIgnored private let keyValidator: any AssistantKeyValidating

    public init(
        credentialStore: any AssistantCredentialStore,
        preferenceStore: any AssistantPreferenceStore,
        keyValidator: any AssistantKeyValidating,
        assistant: any ChildDataAssistant
    ) {
        self.credentialStore = credentialStore
        self.preferenceStore = preferenceStore
        self.keyValidator = keyValidator
        self.assistant = assistant
        reload()
    }

    /// Nothing is sent unless all three are true.
    public var isReadyToAsk: Bool {
        hasAPIKey && hasConsent && isEnabled
    }

    public func saveAPIKey(_ apiKey: String) async throws {
        try await keyValidator.validate(apiKey: apiKey, model: modelChoice)
        try credentialStore.saveAPIKey(apiKey)
        assistant.startNewConversation()
        reload()
    }

    public func removeAPIKey() throws {
        try credentialStore.removeAPIKey()
        assistant.startNewConversation()
        reload()
    }

    public func acceptConsent() {
        preferenceStore.acceptedConsentVersion = Self.consentVersion
        reload()
    }

    public func setEnabled(_ isEnabled: Bool) {
        preferenceStore.isEnabled = isEnabled
        reload()
    }

    public func setModelChoice(_ modelChoice: AssistantModelChoice) {
        preferenceStore.modelChoice = modelChoice
        reload()
    }

    public func setIncludesNotes(_ includesNotes: Bool) {
        preferenceStore.includesNotes = includesNotes
        reload()
    }

    /// Forgets the key and every choice.
    public func reset() throws {
        preferenceStore.removeAll()
        assistant.startNewConversation()
        defer { reload() }
        try credentialStore.removeAPIKey()
    }

    private func reload() {
        hasAPIKey = credentialStore.loadAPIKey() != nil
        hasConsent = preferenceStore.acceptedConsentVersion == Self.consentVersion
        isEnabled = preferenceStore.isEnabled
        modelChoice = preferenceStore.modelChoice
        includesNotes = preferenceStore.includesNotes
    }
}
