extension BabyEvent {
    /// The size of an event: millilitres for a bottle, minutes for a sleep or
    /// breast feed. Other events have no comparable size.
    public var sizeValue: Int? {
        if case let .bottleFeed(feed) = self {
            return feed.amountMilliliters
        }
        return completedDurationMinutes
    }
}
