import Foundation
import SwiftData

@Model
final class StoredBathEvent {
    #Index<StoredBathEvent>([\.childID], [\.childID, \.occurredAt], [\.id], [\.lastSyncedAt])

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
    var usedShampoo: Bool = false
    var usedSoap: Bool = false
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
        usedShampoo: Bool,
        usedSoap: Bool,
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
        self.usedShampoo = usedShampoo
        self.usedSoap = usedSoap
        self.syncStateRawValue = syncStateRawValue
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorCode = lastSyncErrorCode
    }
}

extension StoredBathEvent: SyncTrackedModel {
    var syncReference: SyncRecordReference {
        SyncRecordReference(recordType: .bathEvent, recordID: id, childID: childID)
    }

    static func matching(id: UUID) -> Predicate<StoredBathEvent> {
        #Predicate { $0.id == id }
    }

    static func notInSyncState(_ rawValue: String) -> Predicate<StoredBathEvent> {
        #Predicate { $0.syncStateRawValue != rawValue }
    }

    static var mostRecentlySyncedFirst: SortDescriptor<StoredBathEvent> {
        SortDescriptor(\.lastSyncedAt, order: .reverse)
    }
}
