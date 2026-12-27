/// One daily or per-event average, for two periods side by side.
public struct EventMetricDifference: Equatable, Sendable {
    public enum Metric: String, CaseIterable, Sendable {
        case bottleMillilitersPerDay
        case bottleMillilitersPerFeed
        case breastSessionsPerDay
        case breastMinutesPerDay
        case sleepMinutesPerDay
        case sleepMinutesPerSleep
        case nappiesPerDay
    }

    public let metric: Metric
    public let current: Int
    public let earlier: Int

    public var change: Int { current - earlier }
}
