import Foundation
import SwiftData

@Model
final class StoredBreastFeedEvent {
    #Index<StoredBreastFeedEvent>([\.childID], [\.childID, \.startedAt], [\.id], [\.lastSyncedAt])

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
    var sideRawValue: String = ""
    var startedAt: Date = Date()
    var endedAt: Date = Date()
    var leftDurationSeconds: Int?
    var rightDurationSeconds: Int?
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
        sideRawValue: String,
        startedAt: Date,
        endedAt: Date,
        leftDurationSeconds: Int?,
        rightDurationSeconds: Int?,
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
        self.sideRawValue = sideRawValue
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.leftDurationSeconds = leftDurationSeconds
        self.rightDurationSeconds = rightDurationSeconds
        self.syncStateRawValue = syncStateRawValue
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorCode = lastSyncErrorCode
    }
}

extension StoredBreastFeedEvent: SyncTrackedModel {
    var syncReference: SyncRecordReference {
        SyncRecordReference(recordType: .breastFeedEvent, recordID: id, childID: childID)
    }

    static func matching(id: UUID) -> Predicate<StoredBreastFeedEvent> {
        #Predicate { $0.id == id }
    }

    static func notInSyncState(_ rawValue: String) -> Predicate<StoredBreastFeedEvent> {
        #Predicate { $0.syncStateRawValue != rawValue }
    }

    static var mostRecentlySyncedFirst: SortDescriptor<StoredBreastFeedEvent> {
        SortDescriptor(\.lastSyncedAt, order: .reverse)
    }
}
