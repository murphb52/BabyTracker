import BabyTrackerDomain
import Foundation

@MainActor
final class UserDefaultsAssistantPreferenceStore: AssistantPreferenceStore {
    private enum DefaultsKey {
        static let provider = "assistant.provider"
        static let modelChoice = "assistant.modelChoice"
        static let includesNotes = "assistant.includesNotes"
        static let isEnabled = "assistant.isEnabled"
        // Claude's keeps the name it had before there was a second provider.
        static let claudeConsentVersion = "assistant.consentVersion"
        static let openAIConsentVersion = "assistant.openAIConsentVersion"
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var provider: AssistantProvider {
        get {
            userDefaults.string(forKey: DefaultsKey.provider)
                .flatMap(AssistantProvider.init(rawValue:)) ?? .claude
        }
        set { userDefaults.set(newValue.rawValue, forKey: DefaultsKey.provider) }
    }

    var modelChoice: AssistantModelChoice {
        get {
            userDefaults.string(forKey: DefaultsKey.modelChoice)
                .flatMap(AssistantModelChoice.init(rawValue:)) ?? .mostCapable
        }
        set { userDefaults.set(newValue.rawValue, forKey: DefaultsKey.modelChoice) }
    }

    var includesNotes: Bool {
        get { userDefaults.object(forKey: DefaultsKey.includesNotes) as? Bool ?? true }
        set { userDefaults.set(newValue, forKey: DefaultsKey.includesNotes) }
    }

    var isEnabled: Bool {
        get { userDefaults.object(forKey: DefaultsKey.isEnabled) as? Bool ?? true }
        set { userDefaults.set(newValue, forKey: DefaultsKey.isEnabled) }
    }

    func acceptedConsentVersion(for provider: AssistantProvider) -> Int? {
        userDefaults.object(forKey: consentKey(for: provider)) as? Int
    }

    func setAcceptedConsentVersion(_ version: Int?, for provider: AssistantProvider) {
        userDefaults.set(version, forKey: consentKey(for: provider))
    }

    func removeAll() {
        let keys = [
            DefaultsKey.provider,
            DefaultsKey.modelChoice,
            DefaultsKey.includesNotes,
            DefaultsKey.isEnabled,
            DefaultsKey.claudeConsentVersion,
            DefaultsKey.openAIConsentVersion,
        ]
        for key in keys {
            userDefaults.removeObject(forKey: key)
        }
    }

    private func consentKey(for provider: AssistantProvider) -> String {
        switch provider {
        case .claude: DefaultsKey.claudeConsentVersion
        case .openAI: DefaultsKey.openAIConsentVersion
        }
    }
}
