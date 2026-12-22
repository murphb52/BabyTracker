import Foundation

@MainActor
public struct BuildTimelineStripDatasetUseCase {
    public static let defaultSlotMinutes = 5
    public static let defaultMinimumVisibleDays = 7

    private let slotMinutes: Int
    private let minimumVisibleDays: Int

    public init(
        slotMinutes: Int = BuildTimelineStripDatasetUseCase.defaultSlotMinutes,
        minimumVisibleDays: Int = BuildTimelineStripDatasetUseCase.defaultMinimumVisibleDays
    ) {
        self.slotMinutes = slotMinutes
        self.minimumVisibleDays = minimumVisibleDays
    }

    public func execute(
        events: [BabyEvent],
        calendar: Calendar,
        now: Date = .now
    ) -> TimelineStripDataset {
        let today = calendar.startOfDay(for: now)
        let minimumStartDay = calendar.date(
            byAdding: .day,
            value: -(minimumVisibleDays - 1),
            to: today
        ) ?? today

        let earliestEventStart = events
            .map(timelineStartDate(for:))
            .min()
            .map(calendar.startOfDay(for:))

        let firstDay = min(minimumStartDay, earliestEventStart ?? minimumStartDay)

        var dayStarts: [Date] = []
        var currentDay = firstDay

        while currentDay <= today {
            dayStarts.append(currentDay)

            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: currentDay) else {
                break
            }
            currentDay = nextDay
        }

        // Calendar arithmetic is slow, so work out the day boundaries once
        // rather than for every event.
        let dayEnds = dayStarts.map { calendar.date(byAdding: .day, value: 1, to: $0) ?? $0 }
        let emptyDay = Array(repeating: TimelineStripSlot(kind: nil), count: slotsPerDay)
        var slotsByDay = Array(repeating: emptyDay, count: dayStarts.count)

        for event in events {
            apply(event: event, to: &slotsByDay, dayStarts: dayStarts, dayEnds: dayEnds, now: now)
        }

        let columns = zip(dayStarts, slotsByDay).map { TimelineStripDayColumn(date: $0, slots: $1) }
        let todayIndex = columns.lastIndex(where: { calendar.isDateInToday($0.date) }) ?? max(0, columns.count - 1)

        return TimelineStripDataset(columns: columns, todayIndex: todayIndex)
    }

    private var slotsPerDay: Int {
        (24 * 60) / slotMinutes
    }

    private func apply(
        event: BabyEvent,
        to slotsByDay: inout [[TimelineStripSlot]],
        dayStarts: [Date],
        dayEnds: [Date],
        now: Date
    ) {
        let eventStart = timelineStartDate(for: event)
        let eventEnd = max(eventStart, timelineEndDate(for: event, now: now))

        for index in firstDayIndex(endingAfter: eventStart, in: dayEnds)..<dayEnds.count {
            let dayStart = dayStarts[index]
            let dayEnd = dayEnds[index]

            if dayStart >= eventEnd {
                break
            }

            let visibleStart = max(dayStart, eventStart)
            let visibleEnd = min(dayEnd, eventEnd)

            guard visibleEnd > visibleStart else {
                continue
            }

            let startMinute = minuteOfDay(for: visibleStart, relativeTo: dayStart)
            let endMinute = max(startMinute + 1, minuteOfDay(for: visibleEnd, relativeTo: dayStart))
            let startSlot = max(0, startMinute / slotMinutes)
            let endSlot = min(slotsPerDay, (endMinute + (slotMinutes - 1)) / slotMinutes)

            guard startSlot < endSlot else {
                continue
            }

            for slot in startSlot..<endSlot {
                let existingKind = slotsByDay[index][slot].kind
                if priority(of: event.kind) >= priority(of: existingKind) {
                    slotsByDay[index][slot] = TimelineStripSlot(kind: event.kind)
                }
            }
        }
    }

    /// Binary search for the first day that ends after `date`, or the number of
    /// days when there is none. A linear search here made the strip's cost grow
    /// with the square of the history.
    private func firstDayIndex(endingAfter date: Date, in dayEnds: [Date]) -> Int {
        var lowerBound = 0
        var upperBound = dayEnds.count

        while lowerBound < upperBound {
            let middle = (lowerBound + upperBound) / 2
            if dayEnds[middle] > date {
                upperBound = middle
            } else {
                lowerBound = middle + 1
            }
        }

        return lowerBound
    }

    private func priority(of kind: BabyEventKind?) -> Int {
        switch kind {
        case .sleep:
            return 4
        case .breastFeed:
            return 3
        case .bath:
            return 3
        case .bottleFeed:
            return 2
        case .food:
            return 2
        case .medication:
            return 2
        case .nappy:
            return 1
        case nil:
            return 0
        }
    }

    private func minuteOfDay(
        for date: Date,
        relativeTo dayStart: Date
    ) -> Int {
        let interval = date.timeIntervalSince(dayStart)
        return max(0, min(1_440, Int(interval / 60)))
    }

    private func timelineStartDate(for event: BabyEvent) -> Date {
        switch event {
        case let .bath(bath):
            return bath.metadata.occurredAt
        case let .medication(medication):
            return medication.metadata.occurredAt
        case let .breastFeed(feed):
            return feed.startedAt
        case let .bottleFeed(feed):
            return feed.metadata.occurredAt
        case let .food(food):
            return food.metadata.occurredAt
        case let .sleep(sleep):
            return sleep.startedAt
        case let .nappy(nappy):
            return nappy.metadata.occurredAt
        }
    }

    private func timelineEndDate(
        for event: BabyEvent,
        now: Date
    ) -> Date {
        switch event {
        case let .bath(bath):
            return bath.metadata.occurredAt.addingTimeInterval(TimeInterval(slotMinutes * 60))
        case let .medication(medication):
            return medication.metadata.occurredAt.addingTimeInterval(TimeInterval(slotMinutes * 60))
        case let .breastFeed(feed):
            return feed.endedAt
        case let .bottleFeed(feed):
            return feed.metadata.occurredAt.addingTimeInterval(TimeInterval(slotMinutes * 60))
        case let .food(food):
            return food.metadata.occurredAt.addingTimeInterval(TimeInterval(slotMinutes * 60))
        case let .sleep(sleep):
            return sleep.endedAt ?? now
        case let .nappy(nappy):
            return nappy.metadata.occurredAt.addingTimeInterval(TimeInterval(slotMinutes * 60))
        }
    }
}
