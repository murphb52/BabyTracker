import Foundation
import SwiftData

@Model
final class StoredFoodEvent {
    #Index<StoredFoodEvent>([\.childID], [\.childID, \.occurredAt], [\.id], [\.lastSyncedAt])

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
    var foodName: String = ""
    var amount: Double = 0
    var unitRawValue: String = ""
    var customUnitLabel: String?
    var syncStateRawValue: String = ""
    var lastSyncedAt: Date?
    var lastSyncErrorCode: String?

    init(id: UUID, childID: UUID, occurredAt: Date, createdAt: Date, createdBy: UUID, updatedAt: Date, updatedBy: UUID, notes: String, isDeleted: Bool, deletedAt: Date?, foodName: String, amount: Double, unitRawValue: String, customUnitLabel: String?, syncStateRawValue: String, lastSyncedAt: Date?, lastSyncErrorCode: String?) {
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
        self.foodName = foodName
        self.amount = amount
        self.unitRawValue = unitRawValue
        self.customUnitLabel = customUnitLabel
        self.syncStateRawValue = syncStateRawValue
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorCode = lastSyncErrorCode
    }
}

extension StoredFoodEvent: SyncTrackedModel {
    var syncReference: SyncRecordReference {
        SyncRecordReference(recordType: .foodEvent, recordID: id, childID: childID)
    }

    static func matching(id: UUID) -> Predicate<StoredFoodEvent> {
        #Predicate { $0.id == id }
    }

    static func notInSyncState(_ rawValue: String) -> Predicate<StoredFoodEvent> {
        #Predicate { $0.syncStateRawValue != rawValue }
    }

    static var mostRecentlySyncedFirst: SortDescriptor<StoredFoodEvent> {
        SortDescriptor(\.lastSyncedAt, order: .reverse)
    }
}
