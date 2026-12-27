import Observation

/// State for entering and checking an API key.
@MainActor
@Observable
public final class AssistantSettingsViewModel {
    public var keyDraft = ""
    public var showsConsent = false
    public private(set) var isCheckingKey = false
    public private(set) var errorMessage: String?

    public let setup: AssistantSetup

    public init(setup: AssistantSetup) {
        self.setup = setup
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
            try await setup.saveAPIKey(trimmedKey, for: setup.provider)
            keyDraft = ""
            showsConsent = !setup.hasConsent
        } catch {
            errorMessage = AssistantErrorText.message(for: error)
        }
    }

    public func removeKey() {
        do {
            try setup.removeAPIKey(for: setup.provider)
            errorMessage = nil
        } catch {
            errorMessage = "The key couldn't be removed. Please try again."
        }
    }

    public func acceptConsent() {
        setup.acceptConsent(for: setup.provider)
        showsConsent = false
    }

    private var trimmedKey: String {
        keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
