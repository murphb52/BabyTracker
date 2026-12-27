import BabyTrackerDomain
import Foundation

/// One conversation with an OpenAI model. OpenAI is asked to store nothing, so
/// the whole transcript is kept here and sent each time. It is only ever added
/// to, or cut back to the last completed answer.
@MainActor
public final class OpenAISession: AssistantModelSession {
    private static let maximumTokens = 16_000
    private static let effort = "medium"
    private static let policyCodes: Set = ["bio_policy", "misalignment_policy_violation"]

    private let client: OpenAIAPIClient
    private let apiKey: String
    private let model: AssistantModelChoice
    private let tools: [OpenAIRequest.Tool]
    private var items: [JSONValue] = []
    private var committedCount = 0

    public init(
        client: OpenAIAPIClient,
        apiKey: String,
        model: AssistantModelChoice,
        tools: [AssistantToolDefinition]
    ) {
        self.client = client
        self.apiKey = apiKey
        self.model = model
        self.tools = tools.map {
            OpenAIRequest.Tool(name: $0.name, description: $0.description, parameters: $0.inputSchema)
        }
    }

    public func send(_ input: AssistantModelInput) async throws -> AssistantModelOutput {
        items.append(contentsOf: newItems(for: input))
        let response = try await client.createResponse(request(), apiKey: apiKey)
        try checkFinished(response)
        items.append(contentsOf: response.output)
        return try output(from: response)
    }

    public func commit() {
        committedCount = items.count
    }

    public func rollback() {
        items.removeSubrange(committedCount...)
    }

    private func request() -> OpenAIRequest {
        OpenAIRequest(
            model: model.openAIModelID,
            instructions: AssistantInstructions.text,
            input: items,
            tools: tools,
            maxOutputTokens: Self.maximumTokens,
            reasoning: .init(effort: Self.effort),
            store: false,
            // Without stored responses, reasoning is only carried forward if
            // it comes back to the app, encrypted.
            include: ["reasoning.encrypted_content"]
        )
    }

    private func newItems(for input: AssistantModelInput) -> [JSONValue] {
        switch input {
        case let .question(text):
            [.object([
                "type": .string("message"),
                "role": .string("user"),
                "content": .array([.object(["type": .string("input_text"), "text": .string(text)])]),
            ])]
        case let .toolResults(results):
            results.map { result -> JSONValue in
                .object([
                    "type": .string("function_call_output"),
                    "call_id": .string(result.callID),
                    // There is no error flag, so a failed lookup says so.
                    "output": .string(result.isError ? "Error: \(result.content)" : result.content),
                ])
            }
        }
    }

    /// Anything other than a finished reply is never shown as an answer.
    private func checkFinished(_ response: OpenAIResponse) throws {
        let refused = response.output
            .flatMap { $0["content"]?.arrayValue ?? [] }
            .contains { $0["type"]?.stringValue == "refusal" }
        if refused {
            throw AssistantError.declined
        }

        switch response.status {
        case "completed"?:
            return
        case "incomplete"?:
            throw response.incompleteDetails?.reason == "content_filter"
                ? AssistantError.declined
                : AssistantError.incomplete
        case "failed"?:
            switch response.error?.code {
            case let code? where Self.policyCodes.contains(code):
                throw AssistantError.declined
            case "rate_limit_exceeded"?:
                throw AssistantError.rateLimited
            case "server_error"?:
                throw AssistantError.overloaded
            default:
                throw AssistantError.failed
            }
        default:
            throw AssistantError.failed
        }
    }

    private func output(from response: OpenAIResponse) throws -> AssistantModelOutput {
        // Commentary is the model talking while it works, not the answer.
        let text = response.output
            .filter { $0["type"]?.stringValue == "message" && $0["phase"]?.stringValue != "commentary" }
            .flatMap { $0["content"]?.arrayValue ?? [] }
            .filter { $0["type"]?.stringValue == "output_text" }
            .compactMap { $0["text"]?.stringValue }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let calls = try response.output
            .filter { $0["type"]?.stringValue == "function_call" }
            .map { item in
                guard let id = item["call_id"]?.stringValue,
                      let name = item["name"]?.stringValue,
                      let arguments = item["arguments"]?.stringValue else {
                    throw AssistantError.failed
                }
                return AssistantToolCall(id: id, name: name, input: input(from: arguments))
            }
        return AssistantModelOutput(text: text, toolCalls: calls)
    }

    /// Arguments that can't be read become `null`, which the toolbox refuses
    /// with a message the model can act on.
    private func input(from arguments: String) -> JSONValue {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: Data(arguments.utf8)) else {
            return .null
        }
        // A null argument means the same as one left out.
        guard case let .object(object) = value else { return value }
        return .object(object.filter { $0.value != .null })
    }
}
