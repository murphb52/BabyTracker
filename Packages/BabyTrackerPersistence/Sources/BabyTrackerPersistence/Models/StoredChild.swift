import BabyTrackerDomain
import Foundation
import SwiftData

@Model
final class StoredChild {
    var id: UUID = UUID()
    var name: String = ""
    var birthDate: Date?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var createdBy: UUID = UUID()
    var isArchived: Bool = false
    var imageData: Data?
    var preferredFeedVolumeUnitRawValue: String = FeedVolumeUnit.milliliters.rawValue
    /// JSON-encoded `[Int]` of custom bottle quick-select amounts in millilitres. `nil` means app defaults.
    var customBottleAmountsJSON: String?
    var cloudKitZoneName: String?
    var cloudKitZoneOwnerName: String?
    var cloudKitShareRecordName: String?
    var cloudKitDatabaseScopeRawValue: String?
    var syncStateRawValue: String = ""
    var lastSyncedAt: Date?
    var lastSyncErrorCode: String?

    init(
        id: UUID,
        name: String,
        birthDate: Date?,
        createdAt: Date,
        updatedAt: Date,
        createdBy: UUID,
        isArchived: Bool,
        imageData: Data? = nil,
        preferredFeedVolumeUnitRawValue: String = FeedVolumeUnit.milliliters.rawValue,
        customBottleAmountsJSON: String? = nil,
        cloudKitZoneName: String? = nil,
        cloudKitZoneOwnerName: String? = nil,
        cloudKitShareRecordName: String? = nil,
        cloudKitDatabaseScopeRawValue: String? = nil,
        syncStateRawValue: String = "",
        lastSyncedAt: Date? = nil,
        lastSyncErrorCode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.birthDate = birthDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.createdBy = createdBy
        self.isArchived = isArchived
        self.imageData = imageData
        self.preferredFeedVolumeUnitRawValue = preferredFeedVolumeUnitRawValue
        self.customBottleAmountsJSON = customBottleAmountsJSON
        self.cloudKitZoneName = cloudKitZoneName
        self.cloudKitZoneOwnerName = cloudKitZoneOwnerName
        self.cloudKitShareRecordName = cloudKitShareRecordName
        self.cloudKitDatabaseScopeRawValue = cloudKitDatabaseScopeRawValue
        self.syncStateRawValue = syncStateRawValue
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorCode = lastSyncErrorCode
    }
}

extension StoredChild: SyncTrackedModel {
    var syncReference: SyncRecordReference {
        SyncRecordReference(recordType: .child, recordID: id, childID: id)
    }

    static func matching(id: UUID) -> Predicate<StoredChild> {
        #Predicate { $0.id == id }
    }

    static func notInSyncState(_ rawValue: String) -> Predicate<StoredChild> {
        #Predicate { $0.syncStateRawValue != rawValue }
    }

    static var mostRecentlySyncedFirst: SortDescriptor<StoredChild> {
        SortDescriptor(\.lastSyncedAt, order: .reverse)
    }
}
