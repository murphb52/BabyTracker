import BabyTrackerDomain
import Foundation

public struct AssistantChatMessage: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case question
        case answer
        case error
    }

    public let id: UUID
    public let kind: Kind
    public let text: String
    public let evidence: [AssistantEvidence]

    public init(id: UUID = UUID(), kind: Kind, text: String, evidence: [AssistantEvidence] = []) {
        self.id = id
        self.kind = kind
        self.text = text
        self.evidence = evidence
    }
}
