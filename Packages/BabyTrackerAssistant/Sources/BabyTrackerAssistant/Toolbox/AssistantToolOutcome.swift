import BabyTrackerDomain

public struct AssistantToolOutcome: Equatable, Sendable {
    public let result: AssistantToolResult
    public let evidence: [AssistantEvidence]
}
