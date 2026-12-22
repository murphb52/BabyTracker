import Foundation
import SwiftData

@Model
final class StoredNappyEvent {
    #Index<StoredNappyEvent>([\.childID], [\.childID, \.occurredAt], [\.id], [\.lastSyncedAt])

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
    var typeRawValue: String = ""
    var intensityRawValue: String?
    var peeVolumeRawValue: String?
    var pooVolumeRawValue: String?
    var pooColorRawValue: String?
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
        typeRawValue: String,
        intensityRawValue: String?,
        peeVolumeRawValue: String?,
        pooVolumeRawValue: String?,
        pooColorRawValue: String?,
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
        self.typeRawValue = typeRawValue
        self.intensityRawValue = intensityRawValue
        self.peeVolumeRawValue = peeVolumeRawValue
        self.pooVolumeRawValue = pooVolumeRawValue
        self.pooColorRawValue = pooColorRawValue
        self.syncStateRawValue = syncStateRawValue
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorCode = lastSyncErrorCode
    }
}

extension StoredNappyEvent: SyncTrackedModel {
    var syncReference: SyncRecordReference {
        SyncRecordReference(recordType: .nappyEvent, recordID: id, childID: childID)
    }

    static func matching(id: UUID) -> Predicate<StoredNappyEvent> {
        #Predicate { $0.id == id }
    }

    static func notInSyncState(_ rawValue: String) -> Predicate<StoredNappyEvent> {
        #Predicate { $0.syncStateRawValue != rawValue }
    }

    static var mostRecentlySyncedFirst: SortDescriptor<StoredNappyEvent> {
        SortDescriptor(\.lastSyncedAt, order: .reverse)
    }
}
