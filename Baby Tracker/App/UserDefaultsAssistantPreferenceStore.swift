import BabyTrackerDomain
import Foundation

@MainActor
final class UserDefaultsAssistantPreferenceStore: AssistantPreferenceStore {
    private enum DefaultsKey {
        static let modelChoice = "assistant.modelChoice"
        static let includesNotes = "assistant.includesNotes"
        static let isEnabled = "assistant.isEnabled"
        static let consentVersion = "assistant.consentVersion"
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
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

    var acceptedConsentVersion: Int? {
        get { userDefaults.object(forKey: DefaultsKey.consentVersion) as? Int }
        set { userDefaults.set(newValue, forKey: DefaultsKey.consentVersion) }
    }

    func removeAll() {
        for key in [DefaultsKey.modelChoice, DefaultsKey.includesNotes, DefaultsKey.isEnabled, DefaultsKey.consentVersion] {
            userDefaults.removeObject(forKey: key)
        }
    }
}
