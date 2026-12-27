import BabyTrackerDomain
import BabyTrackerFeature
import Foundation
import Testing

@MainActor
struct EventQueryUseCaseTests {
    let childID = UUID()
    let userID = UUID()

    @Test
    func findReturnsNewestFirstAndReportsTheTotalBeforeTheLimit() throws {
        let events = try (1...3).map { try bottle(day: $0, amount: $0 * 10) }

        let result = try FindEventsUseCase().execute(.init(events: events, kinds: [.bottleFeed], limit: 2))

        #expect(result.events.map(\.sizeValue) == [30, 20])
        #expect(result.totalMatchCount == 3)
    }

    @Test
    func findMatchesNamesAndSearchesNotesOnlyWhenAllowed() throws {
        let events = [
            try food(day: 1, name: "Strawberry"),
            try food(day: 2, name: "Banana", notes: "rash after strawberry"),
        ]

        let withNotes = try FindEventsUseCase().execute(.init(events: events, kinds: [.food], searchText: "strawberry"))
        let withoutNotes = try FindEventsUseCase().execute(
            .init(events: events, kinds: [.food], searchText: "strawberry", searchesNotes: false)
        )

        #expect(withNotes.totalMatchCount == 2)
        #expect(withoutNotes.totalMatchCount == 1)
    }

    @Test
    func findExcludesDeletedEventsAndDaysOutsideTheRange() throws {
        var deleted = try bottle(day: 2, amount: 90)
        if case var .bottleFeed(feed) = deleted {
            feed.metadata.markDeleted(by: userID)
            deleted = .bottleFeed(feed)
        }
        let events = [try bottle(day: 1, amount: 60), deleted, try bottle(day: 3, amount: 120)]

        let result = try FindEventsUseCase().execute(
            .init(events: events, kinds: [.bottleFeed], range: try range(1, 2))
        )

        #expect(result.events.map(\.sizeValue) == [60])
    }

    @Test
    func summarySharesASleepOverMidnightBetweenBothDays() throws {
        let events = [try sleep(from: date(day: 1, hour: 22), to: date(day: 2, hour: 1))]

        let groups = try summary(events, kinds: [.sleep], range: try range(1, 2), grouping: .day)

        #expect(groups.map(\.statistics.sleep.totalMinutes) == [120, 60])
        #expect(groups.map(\.statistics.sleep.completedCount) == [0, 1])
    }

    @Test
    func summaryKeepsASleepInProgressOutOfCompletedSleeps() throws {
        let events = [try sleep(from: date(day: 2, hour: 9), to: nil)]

        let statistics = try #require(summary(
            events, kinds: [.sleep], range: try range(2, 2), now: date(day: 2, hour: 10)
        ).first?.statistics)

        #expect(statistics.sleep.isSleepInProgress)
        #expect(statistics.sleep.totalMinutes == 60)
        #expect(statistics.sleep.completedCount == 0)
        #expect(statistics.sleep.averageCompletedSleepMinutes == nil)
    }

    @Test
    func summaryAveragesOnlyDaysWithEntries() throws {
        let events = [try bottle(day: 1, amount: 100), try bottle(day: 3, amount: 200)]

        let statistics = try #require(summary(events, kinds: [.bottleFeed], range: try range(1, 3)).first?.statistics)

        #expect(statistics.dayCount == 3)
        #expect(statistics.daysWithEntries == 2)
        #expect(statistics.bottle.averageMillilitersPerDay == 150)
        #expect(statistics.longestGapMinutes == 48 * 60)
    }

    @Test
    func summaryMatchesTheTrendsScreenForTheSameWeek() throws {
        let now = date(day: 7, hour: 23)
        let events = [
            try bottle(day: 2, amount: 90),
            try bottle(day: 2, amount: 120),
            try bottle(day: 5, amount: 150),
            try sleep(from: date(day: 3, hour: 23), to: date(day: 4, hour: 2)),
            try sleep(from: date(day: 6, hour: 13), to: date(day: 6, hour: 14, minute: 30)),
        ]
        let trends = TrendsSummaryCalculator.makeData(from: events, range: .sevenDays, now: now, calendar: calendar)

        let statistics = try #require(summary(
            events, kinds: [.bottleFeed, .sleep], range: try range(1, 7), now: now
        ).first?.statistics)

        #expect(statistics.bottle.averageMillilitersPerDay == trends.avgDailyBottleMilliliters)
        #expect(statistics.sleep.averageMinutesPerDay == trends.avgDailySleepMinutes)
    }

    @Test
    func summaryRefusesTooManyGroups() throws {
        let longRange = try #require(EventDateRange(
            firstDay: date(day: 1, hour: 0),
            lastDay: date(day: 90, hour: 0),
            calendar: calendar
        ))

        #expect(throws: SummarizeEventsUseCase.Failure.tooManyGroups) {
            try summary([], kinds: [.sleep], range: longRange, grouping: .day)
        }
    }

    @Test
    func daysStayWholeAcrossAClockChange() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let first = try #require(london.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 12)))
        let last = try #require(london.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 12)))

        let range = try #require(EventDateRange(firstDay: first, lastDay: last, calendar: london))

        #expect(range.days(calendar: london).count == 3)
        #expect(range.end.timeIntervalSince(range.start) == 71 * 3_600)
    }

    @Test
    func comparisonUsesDailyAveragesForPeriodsOfDifferentLengths() throws {
        let events = [
            try bottle(day: 1, amount: 100),
            try bottle(day: 2, amount: 100),
            try bottle(day: 8, amount: 160),
        ]

        let result = try CompareEventPeriodsUseCase().execute(.init(
            events: events,
            kinds: [.bottleFeed],
            current: try range(8, 8),
            earlier: try range(1, 7),
            now: date(day: 9, hour: 0),
            calendar: calendar
        ))

        let perDay = try #require(result.differences.first { $0.metric == .bottleMillilitersPerDay })
        #expect(perDay.change == 60)
        #expect(!result.differences.contains { $0.metric == .sleepMinutesPerDay })
    }

    @Test
    func relationshipBandsSleepByBottleSize() throws {
        var events: [BabyEvent] = []
        for day in 1...6 {
            let isBig = day > 3
            events.append(try bottle(day: day, amount: isBig ? 180 : 60))
            events.append(try sleep(
                from: date(day: day, hour: 13),
                to: date(day: day, hour: isBig ? 15 : 14)
            ))
        }

        let result = try relate(events, within: 120)

        #expect(result.pairs.count == 6)
        #expect(result.bands.map(\.lowestFirstValue) == [60, 180])
        #expect(result.bands.map(\.averageSecondValue) == [60, 120])
    }

    @Test
    func relationshipPairsOnlyTheLastBottleBeforeASleepWithinTheWindow() throws {
        let events = [
            try bottle(day: 1, amount: 60, hour: 11),
            try bottle(day: 1, amount: 90, hour: 12),
            try sleep(from: date(day: 1, hour: 13), to: date(day: 1, hour: 14)),
            try bottle(day: 2, amount: 120),
            try sleep(from: date(day: 2, hour: 20), to: date(day: 2, hour: 21)),
        ]

        let result = try relate(events, within: 120)

        #expect(result.firstEventCount == 3)
        #expect(result.pairs.map(\.first.sizeValue) == [90])
        #expect(result.bands.isEmpty)
    }

    // MARK: - Fixtures

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Day 1 is 1 June 2026. Larger days roll into later months.
    private func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func range(_ first: Int, _ last: Int) throws -> EventDateRange {
        try #require(EventDateRange(
            firstDay: date(day: first, hour: 0),
            lastDay: date(day: last, hour: 0),
            calendar: calendar
        ))
    }

    private func metadata(_ occurredAt: Date, notes: String = "") -> EventMetadata {
        EventMetadata(childID: childID, occurredAt: occurredAt, createdBy: userID, notes: notes)
    }

    private func bottle(day: Int, amount: Int, hour: Int = 12) throws -> BabyEvent {
        .bottleFeed(try BottleFeedEvent(metadata: metadata(date(day: day, hour: hour)), amountMilliliters: amount))
    }

    private func food(day: Int, name: String, notes: String = "") throws -> BabyEvent {
        .food(try FoodEvent(
            metadata: metadata(date(day: day, hour: 12), notes: notes),
            foodName: name,
            amount: 1,
            unit: .piece
        ))
    }

    private func sleep(from start: Date, to end: Date?) throws -> BabyEvent {
        .sleep(try SleepEvent(metadata: metadata(end ?? start), startedAt: start, endedAt: end))
    }

    private func summary(
        _ events: [BabyEvent],
        kinds: Set<BabyEventKind>,
        range: EventDateRange,
        grouping: EventGrouping = .wholeRange,
        now: Date? = nil
    ) throws -> [SummarizeEventsUseCase.Group] {
        try SummarizeEventsUseCase().execute(.init(
            events: events,
            kinds: kinds,
            range: range,
            grouping: grouping,
            now: now ?? date(day: 200, hour: 0),
            calendar: calendar
        ))
    }

    private func relate(_ events: [BabyEvent], within minutes: Int) throws -> EventRelationship {
        try RelateEventsUseCase().execute(.init(
            events: events,
            firstKind: .bottleFeed,
            secondKind: .sleep,
            range: try range(1, 30),
            withinMinutes: minutes
        ))
    }
}
