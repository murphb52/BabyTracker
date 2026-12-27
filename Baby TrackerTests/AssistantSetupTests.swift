@testable import Baby_Tracker
import BabyTrackerDomain
@testable import BabyTrackerFeature
import Foundation
import Testing

@MainActor
struct AssistantSetupTests {
    @Test
    func nothingCanBeAskedWithoutAKeyConsentAndTheSwitchOn() async throws {
        let setup = AssistantSetup.preview()
        #expect(!setup.isReadyToAsk)

        try await setup.saveAPIKey("test-key")
        #expect(!setup.isReadyToAsk)

        setup.acceptConsent()
        #expect(setup.isReadyToAsk)

        setup.setEnabled(false)
        #expect(!setup.isReadyToAsk)
    }

    @Test
    func aRejectedKeyIsNotSaved() async {
        let viewModel = AssistantSettingsViewModel(setup: .preview())
        viewModel.keyDraft = "invalid-key"

        await viewModel.saveKey()

        #expect(!viewModel.setup.hasAPIKey)
        #expect(viewModel.errorMessage == AssistantErrorText.message(for: AssistantError.invalidAPIKey))
        #expect(!viewModel.showsConsent)
    }

    @Test
    func savingAGoodKeyAsksForConsent() async {
        let viewModel = AssistantSettingsViewModel(setup: .preview())
        viewModel.keyDraft = "  test-key  "

        await viewModel.saveKey()

        #expect(viewModel.setup.hasAPIKey)
        #expect(viewModel.showsConsent)
        #expect(viewModel.keyDraft.isEmpty)
    }

    @Test
    func resetForgetsTheKeyAndEveryChoice() throws {
        let setup = AssistantSetup.preview(isReady: true)
        setup.setModelChoice(.fastest)
        setup.setIncludesNotes(false)

        try setup.reset()

        #expect(!setup.hasAPIKey)
        #expect(!setup.hasConsent)
        #expect(setup.includesNotes)
        #expect(setup.modelChoice == .mostCapable)
    }

    @Test
    func eraseEverythingRemovesTheKey() async throws {
        let model = AppModel.makeInMemoryDemoModel()
        model.createLocalUser(displayName: "Tester")
        try await model.assistantSetup.saveAPIKey("test-key")
        model.assistantSetup.acceptConsent()

        model.nukeAllData()
        for _ in 0..<200 where model.assistantSetup.hasAPIKey {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(!model.assistantSetup.hasAPIKey)
        #expect(!model.assistantSetup.hasConsent)
    }

    @Test
    func theKeychainStoreSavesReplacesAndRemovesAKey() throws {
        let store = KeychainAssistantCredentialStore(service: "BabyTrackerTests.\(UUID().uuidString)")

        #expect(store.loadAPIKey() == nil)
        try store.saveAPIKey("first")
        try store.saveAPIKey("second")
        #expect(store.loadAPIKey() == "second")
        try store.removeAPIKey()
        #expect(store.loadAPIKey() == nil)
    }

    @Test
    func preferencesDefaultToNotesOnAndTheMostCapableModel() throws {
        let userDefaults = try #require(UserDefaults(suiteName: "BabyTrackerTests.assistant"))
        userDefaults.removePersistentDomain(forName: "BabyTrackerTests.assistant")
        let store = UserDefaultsAssistantPreferenceStore(userDefaults: userDefaults)

        #expect(store.includesNotes)
        #expect(store.isEnabled)
        #expect(store.modelChoice == .mostCapable)
        #expect(store.acceptedConsentVersion == nil)

        store.acceptedConsentVersion = 1
        store.includesNotes = false
        #expect(store.acceptedConsentVersion == 1)
        #expect(!store.includesNotes)

        store.removeAll()
        #expect(store.includesNotes)
        #expect(store.acceptedConsentVersion == nil)
    }
}
