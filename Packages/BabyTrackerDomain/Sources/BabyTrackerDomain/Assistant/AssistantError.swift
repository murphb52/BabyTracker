public enum AssistantError: Error, Equatable, Sendable {
    case missingAPIKey
    case invalidAPIKey
    case noCredit
    case noPermission
    case rateLimited
    case overloaded
    case offline
    /// The model declined to answer.
    case declined
    /// The answer was cut off or needed too many lookups.
    case incomplete
    case failed
}
