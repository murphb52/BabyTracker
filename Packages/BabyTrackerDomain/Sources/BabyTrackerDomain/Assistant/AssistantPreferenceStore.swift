@MainActor
public protocol AssistantPreferenceStore: AnyObject {
    var modelChoice: AssistantModelChoice { get set }
    var includesNotes: Bool { get set }
    var isEnabled: Bool { get set }
    /// The consent wording the caregiver last agreed to, if any.
    var acceptedConsentVersion: Int? { get set }
    func removeAll()
}
