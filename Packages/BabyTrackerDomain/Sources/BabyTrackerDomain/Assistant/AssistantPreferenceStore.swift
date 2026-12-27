@MainActor
public protocol AssistantPreferenceStore: AnyObject {
    /// Who answers when both providers have a key.
    var provider: AssistantProvider { get set }
    var modelChoice: AssistantModelChoice { get set }
    var includesNotes: Bool { get set }
    var isEnabled: Bool { get set }
    /// The consent wording the caregiver last agreed to for this provider, if any.
    func acceptedConsentVersion(for provider: AssistantProvider) -> Int?
    func setAcceptedConsentVersion(_ version: Int?, for provider: AssistantProvider)
    func removeAll()
}
