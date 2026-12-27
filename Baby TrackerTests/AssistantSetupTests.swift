@testable import Baby_Tracker
import BabyTrackerDomain
@testable import BabyTrackerFeature
import Foundation
import Security
import Testing

@MainActor
struct AssistantSetupTests {
    @Test
    func nothingCanBeAskedWithoutAKeyConsentAndTheSwitchOn() async throws {
        let setup = AssistantSetup.preview()
        #expect(!setup.isReadyToAsk)

        try await setup.saveAPIKey("test-key", for: .claude)
        #expect(!setup.isReadyToAsk)

        setup.acceptConsent(for: .claude)
        #expect(setup.isReadyToAsk)

        setup.setEnabled(false)
        #expect(!setup.isReadyToAsk)
    }

    @Test
    func aRejectedKeyIsNotSaved() async {
        let viewModel = AssistantAPIKeyViewModel(setup: .preview(), provider: .claude)
        viewModel.keyDraft = "invalid-key"

        await viewModel.saveKey()

        #expect(!viewModel.setup.hasAPIKey)
        #expect(viewModel.errorMessage == AssistantErrorText.message(for: AssistantError.invalidAPIKey, provider: .claude))
        #expect(!viewModel.showsConsent)
    }

    @Test
    func savingAGoodKeyAsksForConsent() async {
        let viewModel = AssistantAPIKeyViewModel(setup: .preview(), provider: .claude)
        viewModel.keyDraft = "  test-key  "

        await viewModel.saveKey()

        #expect(viewModel.setup.hasAPIKey)
        #expect(viewModel.showsConsent)
        #expect(viewModel.keyDraft.isEmpty)
    }

    @Test
    func aSecondKeyAsksForItsOwnConsent() async {
        let setup = AssistantSetup.preview(isReady: true)
        let viewModel = AssistantAPIKeyViewModel(setup: setup, provider: .openAI)
        viewModel.keyDraft = "test-key"

        await viewModel.saveKey()

        #expect(viewModel.showsConsent)
        viewModel.acceptConsent()
        #expect(setup.consentedProviders == [.claude, .openAI])
        #expect(setup.provider == .claude)
    }

    @Test
    func errorsNameTheProviderThatWasAsked() {
        let claude = AssistantErrorText.message(for: AssistantError.overloaded, provider: .claude)
        let openAI = AssistantErrorText.message(for: AssistantError.overloaded, provider: .openAI)

        #expect(claude.contains("Claude"))
        #expect(openAI.contains("OpenAI"))
    }

    @Test
    func resetForgetsTheKeyAndEveryChoice() throws {
        let setup = AssistantSetup.preview(isReady: true)
        setup.setModelChoice(.fastest)
        setup.setIncludesNotes(false)

        try setup.reset()

        #expect(setup.provider == .claude)
        #expect(setup.providersWithKey.isEmpty)
        #expect(setup.consentedProviders.isEmpty)
        #expect(setup.includesNotes)
        #expect(setup.modelChoice == .mostCapable)
    }

    @Test
    func eraseEverythingRemovesTheKey() async throws {
        let model = AppModel.makeInMemoryDemoModel()
        model.createLocalUser(displayName: "Tester")
        try await model.assistantSetup.saveAPIKey("test-key", for: .claude)
        try await model.assistantSetup.saveAPIKey("other-key", for: .openAI)
        model.assistantSetup.acceptConsent(for: .claude)

        model.nukeAllData()
        for _ in 0..<200 where !model.assistantSetup.providersWithKey.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(model.assistantSetup.providersWithKey.isEmpty)
        #expect(model.assistantSetup.consentedProviders.isEmpty)
    }

    @Test
    func theKeychainStoreSavesReplacesAndRemovesAKey() throws {
        let store = KeychainAssistantCredentialStore(service: "BabyTrackerTests.\(UUID().uuidString)")

        #expect(store.loadAPIKey(for: .claude) == nil)
        try store.saveAPIKey("first", for: .claude)
        try store.saveAPIKey("second", for: .claude)
        try store.saveAPIKey("other", for: .openAI)
        #expect(store.loadAPIKey(for: .claude) == "second")
        #expect(store.loadAPIKey(for: .openAI) == "other")
        try store.removeAPIKey(for: .claude)
        #expect(store.loadAPIKey(for: .claude) == nil)
        #expect(store.loadAPIKey(for: .openAI) == "other")
        try store.removeAPIKey(for: .openAI)
    }

    @Test
    func aClaudeKeyAndConsentSavedBeforeOpenAIStillWork() throws {
        let service = "BabyTrackerTests.\(UUID().uuidString)"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "claude-api-key",
        ]
        let added = query.merging([kSecValueData as String: Data("old-key".utf8)]) { $1 }
        #expect(SecItemAdd(added as CFDictionary, nil) == errSecSuccess)
        defer { SecItemDelete(query as CFDictionary) }
        let userDefaults = try #require(UserDefaults(suiteName: service))
        userDefaults.set(1, forKey: "assistant.consentVersion")
        defer { userDefaults.removePersistentDomain(forName: service) }

        let credentials = KeychainAssistantCredentialStore(service: service)
        let preferences = UserDefaultsAssistantPreferenceStore(userDefaults: userDefaults)

        #expect(preferences.provider == .claude)
        #expect(credentials.loadAPIKey(for: .claude) == "old-key")
        #expect(preferences.acceptedConsentVersion(for: .claude) == 1)
        #expect(preferences.acceptedConsentVersion(for: .openAI) == nil)
    }

    @Test
    func theOnlyKeySavedIsTheOneUsed() async throws {
        let setup = AssistantSetup.preview()

        try await setup.saveAPIKey("test-key", for: .openAI)

        #expect(setup.provider == .openAI)
        #expect(setup.hasAPIKey)
    }

    @Test
    func addingASecondKeyKeepsTheProvider() async throws {
        let setup = AssistantSetup.preview(isReady: true)

        try await setup.saveAPIKey("other-key", for: .openAI)

        #expect(setup.provider == .claude)
        #expect(setup.providersWithKey == [.claude, .openAI])
    }

    @Test
    func removingTheKeyInUseSwitchesToTheOtherOne() throws {
        let setup = AssistantSetup.preview(keys: [.claude, .openAI], consented: [.claude, .openAI])

        try setup.removeAPIKey(for: .claude)

        #expect(setup.provider == .openAI)
        #expect(setup.isReadyToAsk)
    }

    @Test
    func eachProviderNeedsItsOwnConsent() {
        let setup = AssistantSetup.preview(keys: [.claude, .openAI], consented: [.claude])

        setup.setProvider(.openAI)
        #expect(!setup.isReadyToAsk)

        setup.acceptConsent(for: .openAI)
        #expect(setup.isReadyToAsk)
    }

    @Test
    func preferencesDefaultToNotesOnAndTheMostCapableModel() throws {
        let userDefaults = try #require(UserDefaults(suiteName: "BabyTrackerTests.assistant"))
        userDefaults.removePersistentDomain(forName: "BabyTrackerTests.assistant")
        let store = UserDefaultsAssistantPreferenceStore(userDefaults: userDefaults)

        #expect(store.includesNotes)
        #expect(store.isEnabled)
        #expect(store.modelChoice == .mostCapable)
        #expect(store.provider == .claude)
        #expect(store.acceptedConsentVersion(for: .claude) == nil)

        store.provider = .openAI
        store.setAcceptedConsentVersion(1, for: .openAI)
        store.includesNotes = false
        #expect(store.provider == .openAI)
        #expect(store.acceptedConsentVersion(for: .openAI) == 1)
        #expect(store.acceptedConsentVersion(for: .claude) == nil)
        #expect(!store.includesNotes)

        store.removeAll()
        #expect(store.provider == .claude)
        #expect(store.includesNotes)
        #expect(store.acceptedConsentVersion(for: .openAI) == nil)
    }
}
