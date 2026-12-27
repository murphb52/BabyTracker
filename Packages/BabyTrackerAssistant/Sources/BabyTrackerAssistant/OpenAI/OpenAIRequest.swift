/// The body of a Responses API request. Nothing here may change during a
/// conversation except the growing list of input items.
struct OpenAIRequest: Encodable {
    struct Tool: Encodable {
        let type = "function"
        let name: String
        let description: String
        let parameters: JSONValue
        /// Off, because some inputs are optional and the toolbox checks them
        /// all. Left out, OpenAI may rewrite the schema to make them required.
        let strict = false

        enum CodingKeys: String, CodingKey {
            case type, name, description, parameters, strict
        }
    }

    struct Reasoning: Encodable {
        let effort: String
    }

    let model: String
    let instructions: String
    let input: [JSONValue]
    let tools: [Tool]
    let maxOutputTokens: Int
    let reasoning: Reasoning
    let store: Bool
    let include: [String]

    enum CodingKeys: String, CodingKey {
        case model, instructions, input, tools, reasoning, store, include
        case maxOutputTokens = "max_output_tokens"
    }
}
