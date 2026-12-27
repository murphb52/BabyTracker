import Foundation

/// Calculates `EventStatistics` with the same rules as the Summary screen.
struct EventStatisticsCalculator {
    let now: Date
    let calendar: Calendar

    /// `events` should already be limited to the kinds being asked about, but
    /// not to the range: a sleep that began before it can still overlap it.
    func statistics(for events: [BabyEvent], in range: EventDateRange) -> EventStatistics {
        let logged = events
            .filter { range.contains($0.metadata.occurredAt) && $0.metadata.occurredAt <= now }
            .sorted { $0.metadata.occurredAt < $1.metadata.occurredAt }
        let days = range.days(calendar: calendar)
        let sleepByDay = sleepMinutesByDay(events, days: days)

        return EventStatistics(
            eventCount: logged.count,
            dayCount: days.count,
            daysWithEntries: dayCount(of: logged),
            longestGapMinutes: longestGapMinutes(logged),
            bottle: bottle(logged),
            breastFeeding: breastFeeding(logged),
            sleep: sleep(logged, byDay: sleepByDay, events: events, range: range),
            nappy: nappy(logged),
            foods: totals(logged.compactMap { if case let .food(food) = $0 { food.foodName } else { nil } }),
            medications: totals(logged.compactMap { if case let .medication(dose) = $0 { dose.medicineName } else { nil } }),
            bathCount: logged.filter { $0.kind == .bath }.count
        )
    }

    private func bottle(_ events: [BabyEvent]) -> EventStatistics.Bottle {
        let feeds = events.filter { $0.kind == .bottleFeed }
        let total = feeds.reduce(0) { total, event in
            if case let .bottleFeed(feed) = event { total + feed.amountMilliliters } else { total }
        }
        let days = dayCount(of: feeds)
        return .init(
            feedCount: feeds.count,
            totalMilliliters: total,
            daysWithEntries: days,
            averageMillilitersPerDay: average(total, over: days),
            averageMillilitersPerFeed: average(total, over: feeds.count)
        )
    }

    private func breastFeeding(_ events: [BabyEvent]) -> EventStatistics.BreastFeeding {
        let feeds = events.filter { $0.kind == .breastFeed }
        let total = feeds.compactMap(\.completedDurationMinutes).reduce(0, +)
        let days = dayCount(of: feeds)
        return .init(
            sessionCount: feeds.count,
            totalMinutes: total,
            daysWithEntries: days,
            averageSessionsPerDay: average(feeds.count, over: days),
            averageMinutesPerDay: average(total, over: days)
        )
    }

    private func sleep(
        _ logged: [BabyEvent],
        byDay: [Int],
        events: [BabyEvent],
        range: EventDateRange
    ) -> EventStatistics.Sleep {
        let lengths = logged.filter { $0.kind == .sleep }.compactMap(\.completedDurationMinutes)
        let total = byDay.reduce(0, +)
        let days = byDay.filter { $0 > 0 }.count
        let isInProgress = events.contains { event in
            guard case let .sleep(sleep) = event, sleep.endedAt == nil else { return false }
            return sleep.startedAt < range.end && now >= range.start
        }
        return .init(
            completedCount: lengths.count,
            totalMinutes: total,
            daysWithEntries: days,
            averageMinutesPerDay: average(total, over: days),
            averageCompletedSleepMinutes: average(lengths.reduce(0, +), over: lengths.count),
            longestCompletedSleepMinutes: lengths.max(),
            isSleepInProgress: isInProgress
        )
    }

    /// Counts each minute against the day it was slept, so a sleep over
    /// midnight is shared between both days.
    private func sleepMinutesByDay(_ events: [BabyEvent], days: [Date]) -> [Int] {
        days.map { day in
            guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: day) else { return 0 }
            let cap = min(now, dayEnd)
            return events.reduce(0) { total, event in
                guard case let .sleep(sleep) = event else { return total }
                let start = max(sleep.startedAt, day)
                let end = min(sleep.endedAt ?? now, cap)
                return end > start ? total + Int(end.timeIntervalSince(start) / 60) : total
            }
        }
    }

    private func nappy(_ events: [BabyEvent]) -> EventStatistics.Nappy {
        let nappies = events.filter { $0.kind == .nappy }
        var countsByType: [NappyType: Int] = [:]
        for case let .nappy(nappy) in nappies {
            countsByType[nappy.type, default: 0] += 1
        }
        let days = dayCount(of: nappies)
        return .init(
            count: nappies.count,
            countsByType: countsByType,
            daysWithEntries: days,
            averagePerDay: average(nappies.count, over: days)
        )
    }

    /// Groups names regardless of capitals, keeping the most recent spelling.
    private func totals(_ names: [String]) -> [NamedItemTotal] {
        Dictionary(grouping: names) { $0.lowercased() }
            .values
            .map { NamedItemTotal(name: $0.last ?? "", count: $0.count) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }

    private func longestGapMinutes(_ sortedEvents: [BabyEvent]) -> Int? {
        zip(sortedEvents, sortedEvents.dropFirst())
            .map { Int($1.metadata.occurredAt.timeIntervalSince($0.metadata.occurredAt) / 60) }
            .max()
    }

    private func dayCount(of events: [BabyEvent]) -> Int {
        Set(events.map { calendar.startOfDay(for: $0.metadata.occurredAt) }).count
    }

    private func average(_ total: Int, over count: Int) -> Int? {
        count > 0 ? Int((Double(total) / Double(count)).rounded()) : nil
    }
}
