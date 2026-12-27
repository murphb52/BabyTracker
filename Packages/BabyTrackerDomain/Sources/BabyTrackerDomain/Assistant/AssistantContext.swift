import Foundation

/// Everything the assistant may use to answer a question. It deliberately has
/// no name, birth date or photo, so those cannot be sent.
public struct AssistantContext: Sendable {
    /// Only used to keep one child's conversation apart from another's.
    public let childID: UUID
    public let ageDescription: String?
    public let volumeUnit: FeedVolumeUnit
    public let events: [BabyEvent]
    /// Kinds the caregiver has not hidden in the app.
    public let enabledKinds: Set<BabyEventKind>
    public let includesNotes: Bool
    public let now: Date
    public let calendar: Calendar

    public init(
        childID: UUID,
        ageDescription: String?,
        volumeUnit: FeedVolumeUnit,
        events: [BabyEvent],
        enabledKinds: Set<BabyEventKind>,
        includesNotes: Bool,
        now: Date,
        calendar: Calendar
    ) {
        self.childID = childID
        self.ageDescription = ageDescription
        self.volumeUnit = volumeUnit
        self.events = events
        self.enabledKinds = enabledKinds
        self.includesNotes = includesNotes
        self.now = now
        self.calendar = calendar
    }
}
