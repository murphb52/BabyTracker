import BabyTrackerDomain
import Observation

/// Which providers are set up, and the caregiver's choices about the assistant.
/// Screens observe this so they update as soon as a key or consent changes.
@MainActor
@Observable
public final class AssistantSetup {
    public typealias KeyValidatorFactory = @MainActor (AssistantProvider) -> any AssistantKeyValidating

    /// Raise this when what is sent changes, so caregivers are asked again.
    public static let consentVersion = 1

    public private(set) var provider = AssistantProvider.claude
    public private(set) var providersWithKey: Set<AssistantProvider> = []
    public private(set) var consentedProviders: Set<AssistantProvider> = []
    public private(set) var isEnabled = true
    public private(set) var modelChoice = AssistantModelChoice.mostCapable
    public private(set) var includesNotes = true

    @ObservationIgnored let assistant: any ChildDataAssistant
    @ObservationIgnored private let credentialStore: any AssistantCredentialStore
    @ObservationIgnored private let preferenceStore: any AssistantPreferenceStore
    @ObservationIgnored private let makeKeyValidator: KeyValidatorFactory

    public init(
        credentialStore: any AssistantCredentialStore,
        preferenceStore: any AssistantPreferenceStore,
        makeKeyValidator: @escaping KeyValidatorFactory,
        assistant: any ChildDataAssistant
    ) {
        self.credentialStore = credentialStore
        self.preferenceStore = preferenceStore
        self.makeKeyValidator = makeKeyValidator
        self.assistant = assistant
        reload()
    }

    /// Whether the provider in use has a key.
    public var hasAPIKey: Bool {
        providersWithKey.contains(provider)
    }

    /// Whether the caregiver has agreed to send data to the provider in use.
    public var hasConsent: Bool {
        consentedProviders.contains(provider)
    }

    public func hasAPIKey(for provider: AssistantProvider) -> Bool {
        providersWithKey.contains(provider)
    }

    public func hasConsent(for provider: AssistantProvider) -> Bool {
        consentedProviders.contains(provider)
    }

    /// Nothing is sent unless all three are true.
    public var isReadyToAsk: Bool {
        hasAPIKey && hasConsent && isEnabled
    }

    public func saveAPIKey(_ apiKey: String, for provider: AssistantProvider) async throws {
        try await makeKeyValidator(provider).validate(apiKey: apiKey, model: modelChoice)
        try credentialStore.saveAPIKey(apiKey, for: provider)
        // A second key doesn't change who answers. The first one does.
        if credentialStore.loadAPIKey(for: preferenceStore.provider) == nil {
            preferenceStore.provider = provider
        }
        startNewConversationIfUsing(provider)
        reload()
    }

    public func removeAPIKey(for provider: AssistantProvider) throws {
        try credentialStore.removeAPIKey(for: provider)
        startNewConversationIfUsing(provider)
        if provider == preferenceStore.provider,
           let other = AssistantProvider.allCases.first(where: { credentialStore.loadAPIKey(for: $0) != nil }) {
            preferenceStore.provider = other
        }
        reload()
    }

    public func acceptConsent(for provider: AssistantProvider) {
        preferenceStore.setAcceptedConsentVersion(Self.consentVersion, for: provider)
        reload()
    }

    public func setProvider(_ provider: AssistantProvider) {
        preferenceStore.provider = provider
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

    /// Forgets every key and choice.
    public func reset() throws {
        preferenceStore.removeAll()
        assistant.startNewConversation()
        defer { reload() }

        // One key that can't be removed must not leave the others behind.
        var firstError: Error?
        for provider in AssistantProvider.allCases {
            do {
                try credentialStore.removeAPIKey(for: provider)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError {
            throw firstError
        }
    }

    private func startNewConversationIfUsing(_ provider: AssistantProvider) {
        if provider == preferenceStore.provider {
            assistant.startNewConversation()
        }
    }

    private func reload() {
        provider = preferenceStore.provider
        providersWithKey = Set(AssistantProvider.allCases.filter { credentialStore.loadAPIKey(for: $0) != nil })
        consentedProviders = Set(AssistantProvider.allCases.filter {
            preferenceStore.acceptedConsentVersion(for: $0) == Self.consentVersion
        })
        isEnabled = preferenceStore.isEnabled
        modelChoice = preferenceStore.modelChoice
        includesNotes = preferenceStore.includesNotes
    }
}
