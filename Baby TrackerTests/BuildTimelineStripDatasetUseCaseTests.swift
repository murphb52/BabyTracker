import BabyTrackerDomain
import Foundation
import Testing

@MainActor
struct BuildTimelineStripDatasetUseCaseTests {
    private let childID = UUID()
    private let userID = UUID()
    private let slotsPerHour = 60 / BuildTimelineStripDatasetUseCase.defaultSlotMinutes

    @Test
    func sleepAcrossSeveralDaysFillsEachDayItCovers() throws {
        let calendar = try makeCalendar()
        let start = try date(month: 11, day: 3, hour: 22, in: calendar)
        let end = try date(month: 11, day: 5, hour: 2, in: calendar)

        let dataset = BuildTimelineStripDatasetUseCase().execute(
            events: [try sleep(from: start, to: end)],
            calendar: calendar,
            now: try date(month: 11, day: 6, hour: 12, in: calendar)
        )

        #expect(try filledSlots(day: 3, in: dataset, calendar: calendar) == Set(22 * slotsPerHour..<24 * slotsPerHour))
        #expect(try filledSlots(day: 4, in: dataset, calendar: calendar) == Set(0..<24 * slotsPerHour))
        #expect(try filledSlots(day: 5, in: dataset, calendar: calendar) == Set(0..<2 * slotsPerHour))
        #expect(try filledSlots(day: 6, in: dataset, calendar: calendar).isEmpty)
    }

    @Test
    func eventsStayOnTheirOwnDayAcrossAClockChange() throws {
        // Clocks go back in Dublin on 25 October 2026, so that day lasts 25 hours.
        let calendar = try makeCalendar()
        let midnightAfterChange = try date(month: 10, day: 26, hour: 0, in: calendar)

        let dataset = BuildTimelineStripDatasetUseCase().execute(
            events: [
                try bottle(at: try date(month: 10, day: 24, hour: 9, in: calendar)),
                try bottle(at: midnightAfterChange),
            ],
            calendar: calendar,
            now: try date(month: 11, day: 6, hour: 12, in: calendar)
        )

        #expect(dataset.columns.first?.date == calendar.startOfDay(for: try date(month: 10, day: 24, hour: 9, in: calendar)))
        let slotsByDate = Dictionary(uniqueKeysWithValues: dataset.columns.map { ($0.date, $0.slots) })
        let dayOfChange = try date(month: 10, day: 25, hour: 0, in: calendar)
        #expect(slotsByDate[dayOfChange]?.allSatisfy { $0.kind == nil } == true)
        #expect(slotsByDate[midnightAfterChange]?.first?.kind == .bottleFeed)
    }

    @Test
    func eventsAfterTodayAreLeftOut() throws {
        let calendar = try makeCalendar()

        let dataset = BuildTimelineStripDatasetUseCase().execute(
            events: [try bottle(at: try date(month: 11, day: 8, hour: 9, in: calendar))],
            calendar: calendar,
            now: try date(month: 11, day: 6, hour: 12, in: calendar)
        )

        #expect(dataset.columns.count == BuildTimelineStripDatasetUseCase.defaultMinimumVisibleDays)
        #expect(dataset.columns.allSatisfy { $0.slots.allSatisfy { $0.kind == nil } })
    }

    // MARK: - Helpers

    private func makeCalendar() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Dublin"))
        return calendar
    }

    private func date(month: Int, day: Int, hour: Int, in calendar: Calendar) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    private func sleep(from start: Date, to end: Date) throws -> BabyEvent {
        .sleep(try SleepEvent(
            metadata: EventMetadata(childID: childID, occurredAt: end, createdBy: userID),
            startedAt: start,
            endedAt: end
        ))
    }

    private func bottle(at occurredAt: Date) throws -> BabyEvent {
        .bottleFeed(try BottleFeedEvent(
            metadata: EventMetadata(childID: childID, occurredAt: occurredAt, createdBy: userID),
            amountMilliliters: 120
        ))
    }

    /// The filled slot positions on a day in November 2026.
    private func filledSlots(
        day: Int,
        in dataset: TimelineStripDataset,
        calendar: Calendar
    ) throws -> Set<Int> {
        let dayStart = try date(month: 11, day: day, hour: 0, in: calendar)
        let column = try #require(dataset.columns.first { $0.date == dayStart })
        return Set(column.slots.indices.filter { column.slots[$0].kind != nil })
    }
}
