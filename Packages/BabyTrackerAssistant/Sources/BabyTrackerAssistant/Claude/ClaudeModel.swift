import BabyTrackerDomain

extension AssistantModelChoice {
    var claudeModelID: String {
        switch self {
        case .mostCapable: "claude-opus-5-6"
        case .balanced: "claude-sonnet-5-6"
        case .fastest: "claude-haiku-5-5"
        }
    }

    /// Whether a mistaken safety refusal can be retried on another model.
    var supportsClaudeFallback: Bool {
        switch self {
        case .mostCapable, .balanced: true
        case .fastest: false
        }
    }
}
