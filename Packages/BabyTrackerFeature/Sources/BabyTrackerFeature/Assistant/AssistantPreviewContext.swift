import BabyTrackerDomain
import Foundation

/// Sample data for chat previews.
enum AssistantPreviewContext {
    static func make() -> AssistantContext {
        let childID = UUID()
        let bottle = try? BottleFeedEvent(
            metadata: EventMetadata(childID: childID, occurredAt: .now, createdBy: UUID()),
            amountMilliliters: 120,
            milkType: .formula
        )
        return AssistantContext(
            childID: childID,
            ageDescription: "5 months",
            volumeUnit: .milliliters,
            events: bottle.map { [.bottleFeed($0)] } ?? [],
            enabledKinds: Set(BabyEventKind.allCases),
            includesNotes: true,
            now: .now,
            calendar: .current
        )
    }
}
