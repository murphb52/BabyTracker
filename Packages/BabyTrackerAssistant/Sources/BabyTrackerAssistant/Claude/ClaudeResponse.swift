struct ClaudeResponse: Decodable {
    /// Kept as raw JSON so every block can be sent back exactly as received,
    /// including kinds this app does not know about.
    let content: [JSONValue]
    let stopReason: String?

    enum CodingKeys: String, CodingKey {
        case content
        case stopReason = "stop_reason"
    }
}
