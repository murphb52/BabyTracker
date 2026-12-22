import BabyTrackerDomain
import Foundation

@MainActor
public protocol SyncStateRepository: AnyObject {
    func loadPendingRecords() throws -> [SyncRecordReference]
    func isPendingSync(_ record: SyncRecordReference) throws -> Bool
    func updateSyncState(
        for record: SyncRecordReference,
        state: SyncState,
        lastSyncedAt: Date?,
        lastSyncErrorCode: String?
    ) throws
    func saveAnchor(_ anchor: SyncAnchor) throws
    func loadAnchor(
        databaseScope: String,
        zoneName: String?,
        ownerName: String?
    ) throws -> SyncAnchor?
    func loadStatusSummary() throws -> SyncStatusSummary
    /// Groups every local write made by `work`, across all repositories, into
    /// a single save.
    func performBatch(_ work: () throws -> Void) throws
}
