import BabyTrackerDomain
import Foundation

extension AppModel {
    /// What the assistant may look at for the current child. Events of hidden
    /// types are already left out of `events`.
    func makeAssistantContext(now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> AssistantContext? {
        guard let child = currentChild else { return nil }
        return AssistantContext(
            childID: child.id,
            ageDescription: child.birthDate.flatMap {
                ChildAgeDescription.make(birthDate: $0, now: now, calendar: calendar)
            },
            volumeUnit: child.preferredFeedVolumeUnit,
            events: events,
            enabledKinds: enabledEventKinds,
            includesNotes: assistantSetup.includesNotes,
            now: now,
            calendar: calendar
        )
    }
}
