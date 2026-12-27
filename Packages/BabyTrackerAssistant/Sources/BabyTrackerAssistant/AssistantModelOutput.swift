/// Either an answer, or the lookups the model wants before it can give one.
public struct AssistantModelOutput: Equatable, Sendable {
    public let text: String
    public let toolCalls: [AssistantToolCall]

    public init(text: String = "", toolCalls: [AssistantToolCall] = []) {
        self.text = text
        self.toolCalls = toolCalls
    }
}
