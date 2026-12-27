import Foundation

/// How one kind of event lines up with the next one of another kind.
public struct EventRelationship: Equatable, Sendable {
    public struct Pair: Equatable, Sendable {
        public let first: BabyEvent
        public let second: BabyEvent
        /// From the end of `first` to the start of `second`.
        public let delayMinutes: Int
    }

    /// Pairs with a similar size of first event.
    public struct Band: Equatable, Sendable {
        public let lowestFirstValue: Int
        public let highestFirstValue: Int
        public let pairCount: Int
        public let averageSecondValue: Int?
        public let averageDelayMinutes: Int
    }

    public let firstEventCount: Int
    /// Newest first.
    public let pairs: [Pair]
    /// Smallest first event first. Empty when there are too few pairs.
    public let bands: [Band]
}
