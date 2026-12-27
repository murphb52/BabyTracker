import Foundation

/// Totals events over a date range, optionally split into days, weeks or months.
@MainActor
public struct SummarizeEventsUseCase: UseCase {
    public struct Input {
        public let events: [BabyEvent]
        public let kinds: Set<BabyEventKind>
        public let range: EventDateRange
        public let grouping: EventGrouping
        public let now: Date
        public let calendar: Calendar

        public init(
            events: [BabyEvent],
            kinds: Set<BabyEventKind>,
            range: EventDateRange,
            grouping: EventGrouping,
            now: Date,
            calendar: Calendar
        ) {
            self.events = events
            self.kinds = kinds
            self.range = range
            self.grouping = grouping
            self.now = now
            self.calendar = calendar
        }
    }

    public struct Group: Equatable {
        public let range: EventDateRange
        public let statistics: EventStatistics
    }

    public enum Failure: Error, Equatable {
        case tooManyGroups
    }

    /// Keeps a day-by-day summary of a long history from becoming enormous.
    public static let maximumGroupCount = 62

    public init() {}

    public func execute(_ input: Input) throws -> [Group] {
        let ranges = groupRanges(input)
        guard ranges.count <= Self.maximumGroupCount else { throw Failure.tooManyGroups }

        let events = input.events.filter { !$0.metadata.isDeleted && input.kinds.contains($0.kind) }
        let calculator = EventStatisticsCalculator(now: input.now, calendar: input.calendar)
        return ranges.map { Group(range: $0, statistics: calculator.statistics(for: events, in: $0)) }
    }

    private func groupRanges(_ input: Input) -> [EventDateRange] {
        let component: Calendar.Component
        switch input.grouping {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .wholeRange: return [input.range]
        }

        var ranges: [EventDateRange] = []
        var start = input.range.start
        while start < input.range.end, ranges.count <= Self.maximumGroupCount {
            guard let period = input.calendar.dateInterval(of: component, for: start) else { break }
            let end = min(period.end, input.range.end)
            ranges.append(EventDateRange(start: start, end: end))
            start = end
        }
        return ranges
    }
}
