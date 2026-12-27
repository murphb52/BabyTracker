import BabyTrackerDomain
import Foundation

/// One conversation with Claude. The transcript is only ever added to, or cut
/// back to the last completed answer.
@MainActor
public final class ClaudeSession: AssistantModelSession {
    private static let maximumTokens = 16_000
    private static let effort = "medium"

    private let client: ClaudeAPIClient
    private let apiKey: String
    private let model: AssistantModelChoice
    private let tools: [ClaudeRequest.Tool]
    private var messages: [ClaudeRequest.Message] = []
    private var committedCount = 0

    public init(
        client: ClaudeAPIClient,
        apiKey: String,
        model: AssistantModelChoice,
        tools: [AssistantToolDefinition]
    ) {
        self.client = client
        self.apiKey = apiKey
        self.model = model
        self.tools = tools.map {
            ClaudeRequest.Tool(name: $0.name, description: $0.description, inputSchema: $0.inputSchema)
        }
    }

    public func send(_ input: AssistantModelInput) async throws -> AssistantModelOutput {
        messages.append(message(for: input))
        let response = try await client.createMessage(request(), apiKey: apiKey)

        // Anything other than a finished answer or a request for lookups is
        // never shown as an answer.
        switch response.stopReason {
        case "end_turn", "stop_sequence", "tool_use":
            break
        case "refusal":
            throw AssistantError.declined
        case "max_tokens", "model_context_window_exceeded":
            throw AssistantError.incomplete
        default:
            throw AssistantError.failed
        }

        messages.append(ClaudeRequest.Message(role: "assistant", content: response.content))
        return try output(from: response)
    }

    public func commit() {
        committedCount = messages.count
    }

    public func rollback() {
        messages.removeSubrange(committedCount...)
    }

    private func request() -> ClaudeRequest {
        ClaudeRequest(
            model: model.claudeModelID,
            maxTokens: Self.maximumTokens,
            system: AssistantInstructions.text,
            tools: tools,
            messages: messages,
            outputConfig: .init(effort: Self.effort),
            cacheControl: .init(type: "ephemeral"),
            fallbacks: model.supportsClaudeFallback ? "default" : nil
        )
    }

    private func message(for input: AssistantModelInput) -> ClaudeRequest.Message {
        let content: [JSONValue] = switch input {
        case let .question(text):
            [.object(["type": .string("text"), "text": .string(text)])]
        case let .toolResults(results):
            results.map { result in
                var block: [String: JSONValue] = [
                    "type": .string("tool_result"),
                    "tool_use_id": .string(result.callID),
                    "content": .string(result.content),
                ]
                if result.isError {
                    block["is_error"] = .bool(true)
                }
                return .object(block)
            }
        }
        return ClaudeRequest.Message(role: "user", content: content)
    }

    private func output(from response: ClaudeResponse) throws -> AssistantModelOutput {
        // After a fallback, only what follows the hand-over is the answer.
        let lastHandover = response.content.lastIndex { $0["type"]?.stringValue == "fallback" }
        let blocks = response.content.suffix(from: lastHandover.map { $0 + 1 } ?? 0)

        let text = blocks
            .filter { $0["type"]?.stringValue == "text" }
            .compactMap { $0["text"]?.stringValue }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard response.stopReason == "tool_use" else {
            return AssistantModelOutput(text: text)
        }

        let calls = try blocks
            .filter { $0["type"]?.stringValue == "tool_use" }
            .map { block in
                guard let id = block["id"]?.stringValue,
                      let name = block["name"]?.stringValue,
                      let input = block["input"] else {
                    throw AssistantError.failed
                }
                return AssistantToolCall(id: id, name: name, input: input)
            }
        guard !calls.isEmpty else { throw AssistantError.failed }
        return AssistantModelOutput(text: text, toolCalls: calls)
    }
}
