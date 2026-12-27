import Foundation

/// Totals for the events in one date range.
///
/// Daily averages only use days that have entries, like the Summary screen, so
/// a day nobody logged is not read as a day with none.
public struct EventStatistics: Equatable, Sendable {
    public struct Bottle: Equatable, Sendable {
        public let feedCount: Int
        public let totalMilliliters: Int
        public let daysWithEntries: Int
        public let averageMillilitersPerDay: Int?
        public let averageMillilitersPerFeed: Int?
    }

    public struct BreastFeeding: Equatable, Sendable {
        public let sessionCount: Int
        public let totalMinutes: Int
        public let daysWithEntries: Int
        public let averageSessionsPerDay: Int?
        public let averageMinutesPerDay: Int?
    }

    public struct Sleep: Equatable, Sendable {
        public let completedCount: Int
        /// Minutes slept inside the range, including a sleep in progress.
        public let totalMinutes: Int
        public let daysWithEntries: Int
        public let averageMinutesPerDay: Int?
        public let averageCompletedSleepMinutes: Int?
        public let longestCompletedSleepMinutes: Int?
        public let isSleepInProgress: Bool
    }

    public struct Nappy: Equatable, Sendable {
        public let count: Int
        public let countsByType: [NappyType: Int]
        public let daysWithEntries: Int
        public let averagePerDay: Int?
    }

    public let eventCount: Int
    public let dayCount: Int
    public let daysWithEntries: Int
    public let longestGapMinutes: Int?
    public let bottle: Bottle
    public let breastFeeding: BreastFeeding
    public let sleep: Sleep
    public let nappy: Nappy
    public let foods: [NamedItemTotal]
    public let medications: [NamedItemTotal]
    public let bathCount: Int
}
