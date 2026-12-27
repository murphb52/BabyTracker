import BabyTrackerDomain
import Observation

/// State for adding, checking and removing one provider's API key.
@MainActor
@Observable
public final class AssistantAPIKeyViewModel {
    public var keyDraft = ""
    public var showsConsent = false
    public private(set) var isCheckingKey = false
    public private(set) var errorMessage: String?

    public let setup: AssistantSetup
    public let provider: AssistantProvider

    public init(setup: AssistantSetup, provider: AssistantProvider) {
        self.setup = setup
        self.provider = provider
    }

    public var canSaveKey: Bool {
        !isCheckingKey && !trimmedKey.isEmpty
    }

    public func saveKey() async {
        guard canSaveKey else { return }
        isCheckingKey = true
        errorMessage = nil
        defer { isCheckingKey = false }

        do {
            try await setup.saveAPIKey(trimmedKey, for: provider)
            keyDraft = ""
            showsConsent = !setup.hasConsent(for: provider)
        } catch {
            errorMessage = AssistantErrorText.message(for: error, provider: provider)
        }
    }

    public func removeKey() {
        do {
            try setup.removeAPIKey(for: provider)
            errorMessage = nil
        } catch {
            errorMessage = "The key couldn't be removed. Please try again."
        }
    }

    public func acceptConsent() {
        setup.acceptConsent(for: provider)
        showsConsent = false
    }

    private var trimmedKey: String {
        keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
