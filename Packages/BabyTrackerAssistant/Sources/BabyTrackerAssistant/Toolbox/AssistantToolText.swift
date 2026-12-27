import BabyTrackerDomain
import Foundation

/// Writes lookup results as compact text for the model, in the caregiver's
/// units and local time. Notes are included only when the context allows it.
struct AssistantToolText {
    let context: AssistantContext

    private static let maximumNoteLength = 300

    func events(_ result: FindEventsUseCase.Output) -> String {
        guard result.totalMatchCount > 0 else { return "Nothing logged matches." }
        let header = result.events.count < result.totalMatchCount
            ? "Showing the newest \(result.events.count) of \(result.totalMatchCount) matches."
            : "\(result.totalMatchCount) matches, newest first."
        return ([header] + result.events.map(line)).joined(separator: "\n")
    }

    func summary(_ groups: [SummarizeEventsUseCase.Group], kinds: Set<BabyEventKind>) -> String {
        groups
            .map { group in
                "\(label(group.range))\n\(statistics(group.statistics, kinds: kinds))"
            }
            .joined(separator: "\n\n")
    }

    func comparison(
        _ result: CompareEventPeriodsUseCase.Output,
        current: EventDateRange,
        earlier: EventDateRange,
        kinds: Set<BabyEventKind>
    ) -> String {
        var sections = [
            "Later period, \(label(current))\n\(statistics(result.current, kinds: kinds))",
            "Earlier period, \(label(earlier))\n\(statistics(result.earlier, kinds: kinds))",
        ]
        if !result.differences.isEmpty {
            sections.append((["Change from earlier to later:"] + result.differences.map(line)).joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }

    func relationship(_ result: EventRelationship) -> String {
        guard !result.pairs.isEmpty else {
            return "\(result.firstEventCount) first events, none followed by the second within the time allowed."
        }
        var lines = ["\(result.pairs.count) pairs from \(result.firstEventCount) first events."]
        if result.bands.isEmpty {
            lines.append("Too few, or too alike, to compare small with large.")
        } else {
            lines.append("Grouped by the size of the first event:")
            lines += result.bands.map { band in
                let second = band.averageSecondValue.map { "second averages \($0)" } ?? "second has no size"
                return "- first \(band.lowestFirstValue) to \(band.highestFirstValue) (\(band.pairCount) pairs): "
                    + "\(second), starting \(band.averageDelayMinutes) min later on average"
            }
            lines.append("Sizes are ml for bottles and minutes for sleeps and breast feeds.")
        }
        lines.append("Newest pairs:")
        lines += result.pairs.prefix(30).map { pair in
            "- \(line(pair.first)) -> \(pair.delayMinutes) min later: \(line(pair.second))"
        }
        return lines.joined(separator: "\n")
    }

    func timestamp(_ date: Date) -> String {
        format(date, "yyyy-MM-dd HH:mm (EEE)")
    }

    // MARK: - Events

    private func line(_ event: BabyEvent) -> String {
        var line = "\(timestamp(event.metadata.occurredAt)) \(detail(event))"
        let notes = event.metadata.notes
        if context.includesNotes, !notes.isEmpty {
            let flattened = notes.components(separatedBy: .newlines).joined(separator: " ")
            line += " | note: \"\(flattened.prefix(Self.maximumNoteLength))\""
        }
        return line
    }

    private func detail(_ event: BabyEvent) -> String {
        switch event {
        case let .bottleFeed(feed):
            let milk = feed.milkType.map { " \($0.rawValue)" } ?? ""
            return "bottle feed \(volume(feed.amountMilliliters))\(milk)"
        case let .breastFeed(feed):
            let side = feed.side.map { ", \($0.rawValue) side" } ?? ""
            return "breast feed \(duration(event.completedDurationMinutes))\(side), started \(timestamp(feed.startedAt))"
        case let .sleep(sleep):
            guard sleep.endedAt != nil else { return "sleep still in progress, started \(timestamp(sleep.startedAt))" }
            return "sleep \(duration(event.completedDurationMinutes)), started \(timestamp(sleep.startedAt))"
        case let .nappy(nappy):
            let extras = [
                nappy.peeVolume.map { "pee \($0.rawValue)" },
                nappy.pooVolume.map { "poo \($0.rawValue)" },
                nappy.pooColor.map { "colour \($0.rawValue)" },
            ].compactMap { $0 }
            return (["nappy \(nappy.type.rawValue)"] + extras).joined(separator: ", ")
        case let .food(food):
            return "food \(food.foodName), \(food.displayAmount)"
        case let .medication(dose):
            return "medication \(dose.medicineName), \(dose.formattedAmount) \(dose.displayUnit)"
        case let .bath(bath):
            let extras = [bath.usedShampoo ? "shampoo" : nil, bath.usedSoap ? "soap" : nil].compactMap { $0 }
            return extras.isEmpty ? "bath" : "bath with \(extras.joined(separator: " and "))"
        }
    }

    // MARK: - Totals

    private func statistics(_ statistics: EventStatistics, kinds: Set<BabyEventKind>) -> String {
        guard statistics.eventCount > 0 || statistics.sleep.totalMinutes > 0 else {
            return "Nothing logged."
        }
        var lines = [
            "\(statistics.eventCount) events; \(statistics.daysWithEntries) of \(statistics.dayCount) days have entries.",
        ]
        if kinds.contains(.bottleFeed), statistics.bottle.feedCount > 0 {
            let bottle = statistics.bottle
            lines.append(
                "Bottles: \(bottle.feedCount), total \(volume(bottle.totalMilliliters)), "
                    + "\(volume(bottle.averageMillilitersPerDay)) per day, "
                    + "\(volume(bottle.averageMillilitersPerFeed)) per bottle."
            )
        }
        if kinds.contains(.breastFeed), statistics.breastFeeding.sessionCount > 0 {
            let breast = statistics.breastFeeding
            lines.append(
                "Breast feeds: \(breast.sessionCount), total \(duration(breast.totalMinutes)), "
                    + "\(breast.averageSessionsPerDay ?? 0) sessions and \(duration(breast.averageMinutesPerDay)) per day."
            )
        }
        if kinds.contains(.sleep) {
            let sleep = statistics.sleep
            lines.append(
                "Sleep: total \(duration(sleep.totalMinutes)), \(duration(sleep.averageMinutesPerDay)) per day, "
                    + "\(sleep.completedCount) finished sleeps averaging "
                    + "\(duration(sleep.averageCompletedSleepMinutes)), longest "
                    + "\(duration(sleep.longestCompletedSleepMinutes))."
                    + (sleep.isSleepInProgress ? " A sleep is in progress." : "")
            )
        }
        if kinds.contains(.nappy), statistics.nappy.count > 0 {
            let types = NappyType.allCases
                .map { "\($0.rawValue) \(statistics.nappy.countsByType[$0, default: 0])" }
                .joined(separator: ", ")
            lines.append(
                "Nappies: \(statistics.nappy.count) (\(types)), \(statistics.nappy.averagePerDay ?? 0) per day."
            )
        }
        if !statistics.foods.isEmpty {
            lines.append("Foods: " + items(statistics.foods))
        }
        if !statistics.medications.isEmpty {
            lines.append("Medicines: " + items(statistics.medications))
        }
        if kinds.contains(.bath), statistics.bathCount > 0 {
            lines.append("Baths: \(statistics.bathCount).")
        }
        if let gap = statistics.longestGapMinutes {
            lines.append("Longest gap between logged events: \(duration(gap)).")
        }
        return lines.joined(separator: "\n")
    }

    private func items(_ items: [NamedItemTotal]) -> String {
        items.map { "\($0.name) x\($0.count)" }.joined(separator: ", ")
    }

    private func line(_ difference: EventMetricDifference) -> String {
        let sign = difference.change > 0 ? "+" : ""
        let value: (Int) -> String
        switch difference.metric {
        case .bottleMillilitersPerDay, .bottleMillilitersPerFeed:
            value = { volume($0) }
        case .breastMinutesPerDay, .sleepMinutesPerDay, .sleepMinutesPerSleep:
            value = { "\($0) min" }
        case .breastSessionsPerDay, .nappiesPerDay:
            value = { "\($0)" }
        }
        let change = difference.change < 0 ? "-\(value(-difference.change))" : "\(sign)\(value(difference.change))"
        return "- \(difference.metric.rawValue): \(value(difference.earlier)) to \(value(difference.current)) (\(change))"
    }

    // MARK: - Formatting

    private func label(_ range: EventDateRange) -> String {
        let lastDay = context.calendar.date(byAdding: .day, value: -1, to: range.end) ?? range.start
        let first = format(range.start, "yyyy-MM-dd")
        let last = format(lastDay, "yyyy-MM-dd")
        let includesToday = range.contains(context.now) ? " (includes today, which is not over)" : ""
        return (first == last ? first : "\(first) to \(last)") + includesToday
    }

    private func volume(_ milliliters: Int?) -> String {
        guard let milliliters else { return "none" }
        return FeedVolumeConverter.format(amountMilliliters: milliliters, in: context.volumeUnit)
    }

    private func duration(_ minutes: Int?) -> String {
        minutes.map { DurationText.short(minutes: $0) } ?? "none"
    }

    private func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = context.calendar
        formatter.timeZone = context.calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
