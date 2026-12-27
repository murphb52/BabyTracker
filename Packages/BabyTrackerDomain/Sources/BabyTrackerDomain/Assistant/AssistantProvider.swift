/// The company whose model answers. Each has its own key and its own consent.
public enum AssistantProvider: String, CaseIterable, Codable, Sendable {
    case claude
    case openAI
}
