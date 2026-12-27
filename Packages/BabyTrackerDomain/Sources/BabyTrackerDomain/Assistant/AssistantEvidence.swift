import Foundation

/// What was looked up to answer a question. Built by the app from the lookup
/// itself, never from the model's text, so a wrong date range is visible.
public struct AssistantEvidence: Equatable, Sendable {
    public let kinds: Set<BabyEventKind>
    /// Nil when the whole history was searched.
    public let range: EventDateRange?
    public let matchCount: Int

    public init(kinds: Set<BabyEventKind>, range: EventDateRange?, matchCount: Int) {
        self.kinds = kinds
        self.range = range
        self.matchCount = matchCount
    }
}
