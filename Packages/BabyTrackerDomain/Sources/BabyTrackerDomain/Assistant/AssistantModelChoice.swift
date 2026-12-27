/// Which strength of model to use. Each provider maps these to its own models.
public enum AssistantModelChoice: String, CaseIterable, Codable, Sendable {
    case mostCapable
    case balanced
    case fastest
}
