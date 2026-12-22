import Foundation
import SwiftData

@Model
final class StoredSleepEvent {
    #Index<StoredSleepEvent>([\.childID], [\.childID, \.startedAt], [\.childID, \.occurredAt], [\.id], [\.lastSyncedAt])

    var id: UUID = UUID()
    var childID: UUID = UUID()
    var occurredAt: Date = Date()
    var createdAt: Date = Date()
    var createdBy: UUID = UUID()
    var updatedAt: Date = Date()
    var updatedBy: UUID = UUID()
    var notes: String = ""
    var isDeleted: Bool = false
    var deletedAt: Date?
    var startedAt: Date = Date()
    var endedAt: Date?
    var syncStateRawValue: String = ""
    var lastSyncedAt: Date?
    var lastSyncErrorCode: String?

    init(
        id: UUID,
        childID: UUID,
        occurredAt: Date,
        createdAt: Date,
        createdBy: UUID,
        updatedAt: Date,
        updatedBy: UUID,
        notes: String,
        isDeleted: Bool,
        deletedAt: Date?,
        startedAt: Date,
        endedAt: Date?,
        syncStateRawValue: String,
        lastSyncedAt: Date?,
        lastSyncErrorCode: String?
    ) {
        self.id = id
        self.childID = childID
        self.occurredAt = occurredAt
        self.createdAt = createdAt
        self.createdBy = createdBy
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
        self.notes = notes
        self.isDeleted = isDeleted
        self.deletedAt = deletedAt
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.syncStateRawValue = syncStateRawValue
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorCode = lastSyncErrorCode
    }
}

extension StoredSleepEvent: SyncTrackedModel {
    var syncReference: SyncRecordReference {
        SyncRecordReference(recordType: .sleepEvent, recordID: id, childID: childID)
    }

    static func matching(id: UUID) -> Predicate<StoredSleepEvent> {
        #Predicate { $0.id == id }
    }

    static func notInSyncState(_ rawValue: String) -> Predicate<StoredSleepEvent> {
        #Predicate { $0.syncStateRawValue != rawValue }
    }

    static var mostRecentlySyncedFirst: SortDescriptor<StoredSleepEvent> {
        SortDescriptor(\.lastSyncedAt, order: .reverse)
    }
}
