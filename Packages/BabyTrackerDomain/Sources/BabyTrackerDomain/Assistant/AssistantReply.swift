public struct AssistantReply: Equatable, Sendable {
    public let text: String
    public let evidence: [AssistantEvidence]

    public init(text: String, evidence: [AssistantEvidence] = []) {
        self.text = text
        self.evidence = evidence
    }
}
