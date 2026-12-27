struct OpenAIResponse: Decodable {
    struct Failure: Decodable {
        let code: String?
    }

    struct IncompleteDetails: Decodable {
        let reason: String?
    }

    let status: String?
    /// Kept as raw JSON so every item can be sent back exactly as received,
    /// including kinds this app does not know about.
    let output: [JSONValue]
    let error: Failure?
    let incompleteDetails: IncompleteDetails?

    enum CodingKeys: String, CodingKey {
        case status, output, error
        case incompleteDetails = "incomplete_details"
    }
}
