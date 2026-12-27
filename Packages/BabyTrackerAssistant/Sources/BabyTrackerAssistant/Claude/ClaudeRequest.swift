/// The body of a Messages API request. Thinking is left to the model's
/// default, and nothing here may change during a conversation except the
/// growing list of messages.
struct ClaudeRequest: Encodable {
    struct Tool: Encodable {
        let name: String
        let description: String
        let inputSchema: JSONValue

        enum CodingKeys: String, CodingKey {
            case name, description
            case inputSchema = "input_schema"
        }
    }

    struct Message: Encodable, Equatable {
        let role: String
        let content: [JSONValue]
    }

    struct OutputConfig: Encodable {
        let effort: String
    }

    struct CacheControl: Encodable {
        let type: String
    }

    let model: String
    let maxTokens: Int
    let system: String
    let tools: [Tool]
    let messages: [Message]
    let outputConfig: OutputConfig
    let cacheControl: CacheControl
    let fallbacks: String?

    enum CodingKeys: String, CodingKey {
        case model, system, tools, messages, fallbacks
        case maxTokens = "max_tokens"
        case outputConfig = "output_config"
        case cacheControl = "cache_control"
    }
}
