import Foundation

/// Totals two date ranges and works out how the averages changed. Using
/// averages keeps periods of different lengths comparable.
@MainActor
public struct CompareEventPeriodsUseCase: UseCase {
    public struct Input {
        public let events: [BabyEvent]
        public let kinds: Set<BabyEventKind>
        public let current: EventDateRange
        public let earlier: EventDateRange
        public let now: Date
        public let calendar: Calendar

        public init(
            events: [BabyEvent],
            kinds: Set<BabyEventKind>,
            current: EventDateRange,
            earlier: EventDateRange,
            now: Date,
            calendar: Calendar
        ) {
            self.events = events
            self.kinds = kinds
            self.current = current
            self.earlier = earlier
            self.now = now
            self.calendar = calendar
        }
    }

    public struct Output: Equatable {
        public let current: EventStatistics
        public let earlier: EventStatistics
        /// Only metrics that have data in both periods.
        public let differences: [EventMetricDifference]
    }

    public init() {}

    public func execute(_ input: Input) throws -> Output {
        let events = input.events.filter { !$0.metadata.isDeleted && input.kinds.contains($0.kind) }
        let calculator = EventStatisticsCalculator(now: input.now, calendar: input.calendar)
        let current = calculator.statistics(for: events, in: input.current)
        let earlier = calculator.statistics(for: events, in: input.earlier)

        let differences = EventMetricDifference.Metric.allCases.compactMap { metric -> EventMetricDifference? in
            guard let currentValue = value(of: metric, in: current),
                  let earlierValue = value(of: metric, in: earlier) else {
                return nil
            }
            return EventMetricDifference(metric: metric, current: currentValue, earlier: earlierValue)
        }

        return Output(current: current, earlier: earlier, differences: differences)
    }

    private func value(of metric: EventMetricDifference.Metric, in statistics: EventStatistics) -> Int? {
        switch metric {
        case .bottleMillilitersPerDay: statistics.bottle.averageMillilitersPerDay
        case .bottleMillilitersPerFeed: statistics.bottle.averageMillilitersPerFeed
        case .breastSessionsPerDay: statistics.breastFeeding.averageSessionsPerDay
        case .breastMinutesPerDay: statistics.breastFeeding.averageMinutesPerDay
        case .sleepMinutesPerDay: statistics.sleep.averageMinutesPerDay
        case .sleepMinutesPerSleep: statistics.sleep.averageCompletedSleepMinutes
        case .nappiesPerDay: statistics.nappy.averagePerDay
        }
    }
}
