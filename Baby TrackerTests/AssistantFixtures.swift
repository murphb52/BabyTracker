import BabyTrackerAssistant
import BabyTrackerDomain
import Foundation

/// A small, fixed history for assistant tests.
enum AssistantFixtures {
    static let childID = UUID()
    static let userID = UUID()

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static let now = date(day: 10, hour: 18)

    static func date(day: Int, hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))!
    }

    static func events() throws -> [BabyEvent] {
        [
            .medication(try MedicationEvent(
                metadata: metadata(date(day: 9, hour: 8), notes: "after the jabs"),
                medicineName: "Calpol",
                amount: 2.5,
                unit: .ml
            )),
            .bottleFeed(try BottleFeedEvent(
                metadata: metadata(date(day: 10, hour: 9)),
                amountMilliliters: 120,
                milkType: .formula
            )),
        ]
    }

    static func context(
        childID: UUID = childID,
        events: [BabyEvent],
        includesNotes: Bool = true,
        enabledKinds: Set<BabyEventKind> = Set(BabyEventKind.allCases)
    ) -> AssistantContext {
        AssistantContext(
            childID: childID,
            ageDescription: "5 months, 12 days",
            volumeUnit: .milliliters,
            events: events,
            enabledKinds: enabledKinds,
            includesNotes: includesNotes,
            now: now,
            calendar: calendar
        )
    }

    static func call(_ name: String, _ input: [String: JSONValue], id: String = "toolu_1") -> AssistantToolCall {
        AssistantToolCall(id: id, name: name, input: .object(input))
    }

    private static func metadata(_ occurredAt: Date, notes: String = "") -> EventMetadata {
        EventMetadata(childID: childID, occurredAt: occurredAt, createdBy: userID, notes: notes)
    }
}
