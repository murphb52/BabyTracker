import BabyTrackerDomain
import CloudKit
import Foundation
import SwiftData

@MainActor
public final class SwiftDataSyncStateRepository: SyncStateRepository {
    private let store: BabyTrackerModelStore

    public init(store: BabyTrackerModelStore) {
        self.store = store
    }

    public convenience init(isStoredInMemoryOnly: Bool = false) throws {
        let store = try BabyTrackerModelStore(
            isStoredInMemoryOnly: isStoredInMemoryOnly
        )
        self.init(store: store)
    }

    public func loadPendingRecords() throws -> [SyncRecordReference] {
        try unsyncedModels()
            .filter { $0.syncStateRawValue == SyncState.pendingSync.rawValue }
            .map(\.syncReference)
    }

    public func isPendingSync(_ record: SyncRecordReference) throws -> Bool {
        let model = try fetchModel(modelType(for: record.recordType), id: record.recordID)
        return model?.syncStateRawValue == SyncState.pendingSync.rawValue
    }

    public func updateSyncState(
        for record: SyncRecordReference,
        state: SyncState,
        lastSyncedAt: Date?,
        lastSyncErrorCode: String?
    ) throws {
        guard let model = try fetchModel(modelType(for: record.recordType), id: record.recordID) else {
            return
        }

        model.syncStateRawValue = state.rawValue
        model.lastSyncedAt = lastSyncedAt
        model.lastSyncErrorCode = lastSyncErrorCode
        try store.saveChanges()
    }

    public func performBatch(_ work: () throws -> Void) throws {
        try store.performBatch(work)
    }

    public func saveAnchor(_ anchor: SyncAnchor) throws {
        let databaseScope = anchor.databaseScope == .shared ? "shared" : "private"
        let existingAnchor = try fetchAnchor(
            databaseScope: databaseScope,
            zoneName: anchor.zoneID?.zoneName,
            ownerName: anchor.zoneID?.ownerName
        )
        let storedAnchor = existingAnchor ?? StoredSyncAnchor(
            databaseScope: databaseScope,
            zoneName: anchor.zoneID?.zoneName,
            ownerName: anchor.zoneID?.ownerName,
            tokenData: anchor.tokenData,
            lastSyncAt: anchor.lastSyncAt
        )

        storedAnchor.databaseScope = databaseScope
        storedAnchor.zoneName = anchor.zoneID?.zoneName
        storedAnchor.ownerName = anchor.zoneID?.ownerName
        storedAnchor.tokenData = anchor.tokenData
        storedAnchor.lastSyncAt = anchor.lastSyncAt
        storedAnchor.recordTypesIdentifier = anchor.recordTypesIdentifier
        storedAnchor.historyDownloadRecordCount = anchor.historyDownloadRecordCount

        if existingAnchor == nil {
            modelContext.insert(storedAnchor)
        }

        try store.saveChanges()
    }

    public func loadAnchor(
        databaseScope: String,
        zoneName: String?,
        ownerName: String?
    ) throws -> SyncAnchor? {
        guard let storedAnchor = try fetchAnchor(
            databaseScope: databaseScope,
            zoneName: zoneName,
            ownerName: ownerName
        ) else {
            return nil
        }

        return SyncAnchor(
            databaseScope: databaseScope.contains("shared") ? .shared : .private,
            zoneID: zoneName.map { zoneName in
                CKRecordZone.ID(
                    zoneName: zoneName,
                    ownerName: ownerName ?? CKCurrentUserDefaultName
                )
            },
            tokenData: storedAnchor.tokenData,
            lastSyncAt: storedAnchor.lastSyncAt,
            recordTypesIdentifier: storedAnchor.recordTypesIdentifier,
            historyDownloadRecordCount: storedAnchor.historyDownloadRecordCount
        )
    }

    public func loadStatusSummary() throws -> SyncStatusSummary {
        // Only records that aren't up to date affect the state, count or error,
        // so the rest of the history never needs loading.
        let unsyncedModels = try unsyncedModels()
        let syncStates = unsyncedModels.compactMap { SyncState(rawValue: $0.syncStateRawValue) }

        let state: SyncState
        if syncStates.contains(.syncing) {
            state = .syncing
        } else if syncStates.contains(.failed) {
            state = .failed
        } else if syncStates.contains(.pendingSync) {
            state = .pendingSync
        } else {
            state = .upToDate
        }

        return SyncStatusSummary(
            state: state,
            pendingRecordCount: syncStates.filter { $0 == .pendingSync }.count,
            lastSyncAt: try Self.trackedModelTypes.compactMap { try latestSyncDate($0) }.max(),
            lastErrorDescription: unsyncedModels.compactMap(\.lastSyncErrorCode).last
        )
    }

    private static let trackedModelTypes: [any SyncTrackedModel.Type] = [
        StoredChild.self,
        StoredUserIdentity.self,
        StoredMembership.self,
        StoredBreastFeedEvent.self,
        StoredBottleFeedEvent.self,
        StoredFoodEvent.self,
        StoredFoodPreset.self,
        StoredSleepEvent.self,
        StoredNappyEvent.self,
        StoredBathEvent.self,
        StoredMedicationEvent.self,
    ]

    private var modelContext: ModelContext {
        store.modelContainer.mainContext
    }

    private func modelType(for recordType: SyncRecordType) -> any SyncTrackedModel.Type {
        switch recordType {
        case .child: StoredChild.self
        case .user: StoredUserIdentity.self
        case .membership: StoredMembership.self
        case .breastFeedEvent: StoredBreastFeedEvent.self
        case .bottleFeedEvent: StoredBottleFeedEvent.self
        case .foodEvent: StoredFoodEvent.self
        case .foodPreset: StoredFoodPreset.self
        case .sleepEvent: StoredSleepEvent.self
        case .nappyEvent: StoredNappyEvent.self
        case .bathEvent: StoredBathEvent.self
        case .medicationEvent: StoredMedicationEvent.self
        }
    }

    private func unsyncedModels() throws -> [any SyncTrackedModel] {
        try Self.trackedModelTypes.flatMap { try fetchUnsyncedModels($0) }
    }

    private func fetchUnsyncedModels<Model: SyncTrackedModel>(_ type: Model.Type) throws -> [any SyncTrackedModel] {
        try modelContext.fetch(
            FetchDescriptor(predicate: Model.notInSyncState(SyncState.upToDate.rawValue))
        )
    }

    private func fetchModel<Model: SyncTrackedModel>(_ type: Model.Type, id: UUID) throws -> (any SyncTrackedModel)? {
        try modelContext.fetch(FetchDescriptor(predicate: Model.matching(id: id))).first
    }

    private func latestSyncDate<Model: SyncTrackedModel>(_ type: Model.Type) throws -> Date? {
        var descriptor = FetchDescriptor<Model>(sortBy: [Model.mostRecentlySyncedFirst])
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first?.lastSyncedAt
    }

    private func fetchAnchor(
        databaseScope: String,
        zoneName: String?,
        ownerName: String?
    ) throws -> StoredSyncAnchor? {
        try modelContext.fetch(FetchDescriptor<StoredSyncAnchor>())
            .first { anchor in
                anchor.databaseScope == databaseScope &&
                anchor.zoneName == zoneName &&
                anchor.ownerName == ownerName
            }
    }
}
