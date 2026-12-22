import BabyTrackerDomain
import BabyTrackerPersistence
import CloudKit
import Foundation
import Testing

@MainActor
struct SyncStateRepositoryTests {
    @Test
    func reportsPendingRecordsAndFailureState() throws {
        let harness = try RepositoryHarness()
        defer { harness.cleanUp() }

        let owner = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: owner.id)
        let event = try BottleFeedEvent(
            metadata: EventMetadata(
                childID: child.id,
                occurredAt: Date(timeIntervalSince1970: 1_000),
                createdAt: Date(timeIntervalSince1970: 1_000),
                createdBy: owner.id
            ),
            amountMilliliters: 90
        )

        try harness.userIdentityRepository.saveLocalUser(owner)
        try harness.childRepository.saveChild(child)
        try harness.membershipRepository.saveMembership(
            .owner(
                childID: child.id,
                userID: owner.id,
                createdAt: child.createdAt
            )
        )
        try harness.eventRepository.saveEvent(.bottleFeed(event))

        let pendingRecords = try harness.syncRepository.loadPendingRecords()
        let eventRecord = try #require(
            pendingRecords.first(where: { $0.recordType == .bottleFeedEvent })
        )

        try harness.syncRepository.updateSyncState(
            for: eventRecord,
            state: .failed,
            lastSyncedAt: nil,
            lastSyncErrorCode: "network"
        )

        let summary = try harness.syncRepository.loadStatusSummary()

        #expect(pendingRecords.count == 4)
        #expect(summary.state == .failed)
        #expect(summary.pendingRecordCount == 3)
        #expect(summary.lastErrorDescription == "network")
    }

    @Test
    func savesAndLoadsZoneAnchors() throws {
        let harness = try RepositoryHarness()
        defer { harness.cleanUp() }

        let zoneID = CKRecordZone.ID(zoneName: "child-123", ownerName: "owner")
        let anchor = SyncAnchor(
            databaseScope: .shared,
            zoneID: zoneID,
            tokenData: Data([0x01, 0x02, 0x03]),
            lastSyncAt: Date(timeIntervalSince1970: 2_000),
            recordTypesIdentifier: "Child,FoodEvent",
            historyDownloadRecordCount: 200
        )

        try harness.syncRepository.saveAnchor(anchor)

        let loadedAnchor = try #require(
            try harness.syncRepository.loadAnchor(
                databaseScope: "shared",
                zoneName: zoneID.zoneName,
                ownerName: zoneID.ownerName
            )
        )

        #expect(loadedAnchor.databaseScope == .shared)
        #expect(loadedAnchor.zoneID == zoneID)
        #expect(loadedAnchor.tokenData == anchor.tokenData)
        #expect(loadedAnchor.lastSyncAt == anchor.lastSyncAt)
        #expect(loadedAnchor.recordTypesIdentifier == anchor.recordTypesIdentifier)
        #expect(loadedAnchor.historyDownloadRecordCount == 200)
    }

    @Test
    func updatesOnlyTheRequestedRecordOfEachType() throws {
        let harness = try RepositoryHarness()
        defer { harness.cleanUp() }

        let updated = try harness.saveOneRecordOfEachType()
        let untouched = try harness.saveOneRecordOfEachType()
        let syncedAt = Date(timeIntervalSince1970: 5_000)

        for record in updated {
            try harness.syncRepository.updateSyncState(
                for: record,
                state: .upToDate,
                lastSyncedAt: syncedAt,
                lastSyncErrorCode: nil
            )
        }

        let pendingRecords = try harness.syncRepository.loadPendingRecords()
        let summary = try harness.syncRepository.loadStatusSummary()

        #expect(updated.count == SyncRecordType.allCases.count)
        #expect(Set(pendingRecords) == Set(untouched))
        #expect(try updated.allSatisfy { try !harness.syncRepository.isPendingSync($0) })
        #expect(try untouched.allSatisfy { try harness.syncRepository.isPendingSync($0) })
        #expect(summary.state == .pendingSync)
        #expect(summary.pendingRecordCount == untouched.count)
        #expect(summary.lastSyncAt == syncedAt)
    }

    @Test
    func batchedWritesAreSavedEvenWhenTheBatchFails() throws {
        struct BatchError: Error {}

        let harness = try RepositoryHarness()
        defer { harness.cleanUp() }
        let owner = try UserIdentity(displayName: "Alex Parent")

        #expect(throws: BatchError.self) {
            try harness.syncRepository.performBatch {
                try harness.userIdentityRepository.saveUser(owner)
                throw BatchError()
            }
        }

        #expect(try harness.userIdentityRepository.loadUsers(for: [owner.id]) == [owner])
    }

    @Test
    func keepsSystemFieldsSeparateForEachRecord() throws {
        let store = try BabyTrackerModelStore(isStoredInMemoryOnly: true)
        let repository = SwiftDataCloudKitRecordMetadataRepository(store: store)
        let zoneID = CKRecordZone.ID(zoneName: "child-zone", ownerName: CKCurrentUserDefaultName)
        let first = CKRecord.ID(recordName: "first", zoneID: zoneID)
        let second = CKRecord.ID(recordName: "second", zoneID: zoneID)

        try repository.saveSystemFields(Data([1]), for: first, databaseScope: .private)
        try repository.saveSystemFields(Data([2]), for: second, databaseScope: .private)
        try repository.saveSystemFields(Data([3]), for: first, databaseScope: .private)
        try repository.deleteSystemFields(for: second, databaseScope: .private)

        #expect(try repository.loadSystemFields(for: first, databaseScope: .private) == Data([3]))
        #expect(try repository.loadSystemFields(for: first, databaseScope: .shared) == nil)
        #expect(try repository.loadSystemFields(for: second, databaseScope: .private) == nil)
    }

    @Test
    func countsRecordsInOneZoneOnly() throws {
        let store = try BabyTrackerModelStore(isStoredInMemoryOnly: true)
        let repository = SwiftDataCloudKitRecordMetadataRepository(store: store)
        let zoneID = CKRecordZone.ID(zoneName: "child-zone", ownerName: CKCurrentUserDefaultName)
        let otherZoneID = CKRecordZone.ID(zoneName: "other-zone", ownerName: CKCurrentUserDefaultName)

        for name in ["first", "second"] {
            try repository.saveSystemFields(Data([1]), for: CKRecord.ID(recordName: name, zoneID: zoneID), databaseScope: .private)
        }
        try repository.saveSystemFields(Data([1]), for: CKRecord.ID(recordName: "first", zoneID: zoneID), databaseScope: .shared)
        try repository.saveSystemFields(Data([1]), for: CKRecord.ID(recordName: "first", zoneID: otherZoneID), databaseScope: .private)

        #expect(try repository.countRecords(in: zoneID, databaseScope: .private) == 2)
    }
}

extension SyncStateRepositoryTests {
    @MainActor
    private struct RepositoryHarness {
        let childRepository: SwiftDataChildRepository
        let userIdentityRepository: SwiftDataUserIdentityRepository
        let membershipRepository: SwiftDataMembershipRepository
        let eventRepository: SwiftDataEventRepository
        let foodPresetRepository: SwiftDataFoodPresetRepository
        let syncRepository: SwiftDataSyncStateRepository
        private let userDefaults: UserDefaults
        private let suiteName: String

        init() throws {
            let suiteName = "BabyTracker.SyncTests.\(UUID().uuidString)"
            let store = try BabyTrackerModelStore(isStoredInMemoryOnly: true)
            let userDefaults = UserDefaults(suiteName: suiteName)!
            userDefaults.removePersistentDomain(forName: suiteName)

            self.childRepository = SwiftDataChildRepository(store: store)
            self.userIdentityRepository = SwiftDataUserIdentityRepository(store: store, userDefaults: userDefaults)
            self.membershipRepository = SwiftDataMembershipRepository(store: store)
            self.eventRepository = SwiftDataEventRepository(store: store)
            self.foodPresetRepository = SwiftDataFoodPresetRepository(store: store)
            self.syncRepository = SwiftDataSyncStateRepository(store: store)
            self.userDefaults = userDefaults
            self.suiteName = suiteName
        }

        /// Saves a new child with one record of every synced type.
        func saveOneRecordOfEachType() throws -> [SyncRecordReference] {
            let owner = try UserIdentity(displayName: "Alex Parent")
            let child = try Child(name: "Poppy", createdBy: owner.id)
            let membership = Membership.owner(childID: child.id, userID: owner.id, createdAt: child.createdAt)
            let startedAt = Date(timeIntervalSince1970: 1_000)
            let endedAt = Date(timeIntervalSince1970: 2_000)
            func metadata() -> EventMetadata {
                EventMetadata(childID: child.id, occurredAt: endedAt, createdAt: endedAt, createdBy: owner.id)
            }
            let events: [(SyncRecordType, BabyEvent)] = [
                (.breastFeedEvent, .breastFeed(try BreastFeedEvent(metadata: metadata(), side: .left, startedAt: startedAt, endedAt: endedAt))),
                (.bottleFeedEvent, .bottleFeed(try BottleFeedEvent(metadata: metadata(), amountMilliliters: 120))),
                (.foodEvent, .food(try FoodEvent(metadata: metadata(), foodName: "Banana", amount: 1, unit: .piece))),
                (.sleepEvent, .sleep(try SleepEvent(metadata: metadata(), startedAt: startedAt, endedAt: endedAt))),
                (.nappyEvent, .nappy(try NappyEvent(metadata: metadata(), type: .dry))),
                (.bathEvent, .bath(BathEvent(metadata: metadata(), usedShampoo: true, usedSoap: false))),
                (.medicationEvent, .medication(try MedicationEvent(metadata: metadata(), medicineName: "Calpol", amount: 5, unit: .ml))),
            ]
            let preset = try FoodPreset(childID: child.id, foodName: "Banana", amount: 1, unit: .piece, sortOrder: 0, createdBy: owner.id)

            try userIdentityRepository.saveUser(owner)
            try childRepository.saveChild(child)
            try membershipRepository.saveMembership(membership)
            try foodPresetRepository.savePreset(preset)
            for (_, event) in events {
                try eventRepository.saveEvent(event)
            }

            return [
                SyncRecordReference(recordType: .user, recordID: owner.id),
                SyncRecordReference(recordType: .child, recordID: child.id, childID: child.id),
                SyncRecordReference(recordType: .membership, recordID: membership.id, childID: child.id),
                SyncRecordReference(recordType: .foodPreset, recordID: preset.id, childID: child.id),
            ] + events.map { recordType, event in
                SyncRecordReference(recordType: recordType, recordID: event.id, childID: child.id)
            }
        }

        func cleanUp() {
            userDefaults.removePersistentDomain(forName: suiteName)
        }
    }
}
