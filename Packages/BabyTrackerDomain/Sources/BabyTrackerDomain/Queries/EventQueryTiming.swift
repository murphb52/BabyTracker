import Foundation

/// When an event began and finished, and its length, for queries.
extension BabyEvent {
    var queryStart: Date {
        switch self {
        case let .sleep(sleep):
            sleep.startedAt
        case let .breastFeed(feed):
            feed.startedAt
        case .bath, .bottleFeed, .food, .nappy, .medication:
            metadata.occurredAt
        }
    }

    /// Nil while a sleep is still in progress.
    var queryEnd: Date? {
        switch self {
        case let .sleep(sleep):
            sleep.endedAt
        case let .breastFeed(feed):
            feed.endedAt
        case .bath, .bottleFeed, .food, .nappy, .medication:
            metadata.occurredAt
        }
    }

    /// Whole minutes with a one-minute floor, matching the Summary screen.
    /// Nil for events without a length, and for a sleep in progress.
    public var completedDurationMinutes: Int? {
        switch self {
        case .sleep, .breastFeed:
            guard let queryEnd else { return nil }
            return max(1, Int(queryEnd.timeIntervalSince(queryStart) / 60))
        case .bath, .bottleFeed, .food, .nappy, .medication:
            return nil
        }
    }
}
