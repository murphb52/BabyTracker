import BabyTrackerDomain
import Foundation

/// A child's events as last read from storage, newest first.
///
/// Reading months of events takes far longer than saving one, so `AppModel`
/// keeps them and updates only the event that changed.
struct LoadedEventHistory {
    let childID: UUID
    /// The sync engine's `remoteEventChangeCount` when these were loaded.
    let remoteChangeCount: Int
    private(set) var events: [BabyEvent]

    mutating func apply(_ event: BabyEvent) {
        events.removeAll { $0.id == event.id }

        let metadata = event.metadata
        guard metadata.childID == childID, !metadata.isDeleted, metadata.deletedAt == nil else {
            return
        }

        let index = events.firstIndex { $0.metadata.occurredAt <= metadata.occurredAt } ?? events.endIndex
        events.insert(event, at: index)
    }
}
