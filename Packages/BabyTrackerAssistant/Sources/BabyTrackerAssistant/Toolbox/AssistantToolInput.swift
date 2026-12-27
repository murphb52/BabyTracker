import BabyTrackerDomain
import Foundation

/// Reads and checks one tool request. Nothing the model sends is trusted.
struct AssistantToolInput {
    let value: JSONValue
    let calendar: Calendar

    func kinds() throws -> Set<BabyEventKind> {
        let names = value["kinds"]?.arrayValue?.compactMap(\.stringValue) ?? []
        guard !names.isEmpty else { throw AssistantToolInputError(message: "kinds is required.") }
        return Set(try names.map(kind(named:)))
    }

    func kind(_ key: String) throws -> BabyEventKind {
        guard let name = value[key]?.stringValue else {
            throw AssistantToolInputError(message: "\(key) is required.")
        }
        return try kind(named: name)
    }

    func range(from startKey: String, to endKey: String) throws -> EventDateRange {
        guard let range = EventDateRange(
            firstDay: try date(startKey),
            lastDay: try date(endKey),
            calendar: calendar
        ) else {
            throw AssistantToolInputError(message: "\(endKey) is before \(startKey).")
        }
        return range
    }

    func optionalRange(from startKey: String, to endKey: String) throws -> EventDateRange? {
        guard value[startKey] != nil || value[endKey] != nil else { return nil }
        return try range(from: startKey, to: endKey)
    }

    func integer(_ key: String, default defaultValue: Int, in bounds: ClosedRange<Int>) -> Int {
        min(max(value[key]?.intValue ?? defaultValue, bounds.lowerBound), bounds.upperBound)
    }

    func text(_ key: String) -> String? {
        value[key]?.stringValue
    }

    func grouping() throws -> EventGrouping {
        switch text("group_by") {
        case nil, "whole_range": .wholeRange
        case "day": .day
        case "week": .week
        case "month": .month
        default: throw AssistantToolInputError(message: "group_by must be day, week, month or whole_range.")
        }
    }

    private func kind(named name: String) throws -> BabyEventKind {
        guard let match = AssistantToolSchema.kindNames.first(where: { $0.name == name }) else {
            throw AssistantToolInputError(message: "\(name) is not a kind of event.")
        }
        return match.kind
    }

    private func date(_ key: String) throws -> Date {
        let parts = (text(key) ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              calendar.component(.month, from: date) == parts[1],
              calendar.component(.day, from: date) == parts[2] else {
            throw AssistantToolInputError(message: "\(key) must be a real date in the format YYYY-MM-DD.")
        }
        return date
    }
}
