import Foundation

/// Whole calendar days, half-open: `start` is included and `end` is not.
public struct EventDateRange: Equatable, Sendable {
    public let start: Date
    public let end: Date

    /// Both days are included. Returns nil when `lastDay` is before `firstDay`.
    public init?(firstDay: Date, lastDay: Date, calendar: Calendar) {
        let start = calendar.startOfDay(for: firstDay)
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastDay)),
              start < end else {
            return nil
        }
        self.start = start
        self.end = end
    }

    init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    /// The start of every day in the range.
    public func days(calendar: Calendar) -> [Date] {
        var days: [Date] = []
        var day = start
        while day < end {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }
}
