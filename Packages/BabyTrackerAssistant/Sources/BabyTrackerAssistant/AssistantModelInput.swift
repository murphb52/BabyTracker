public enum AssistantModelInput: Equatable, Sendable {
    case question(String)
    case toolResults([AssistantToolResult])
}
