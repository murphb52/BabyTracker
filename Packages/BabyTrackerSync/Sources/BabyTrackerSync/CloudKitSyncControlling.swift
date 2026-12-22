import BabyTrackerDomain
import BabyTrackerPersistence
import Foundation

@MainActor
public protocol CloudKitSyncControlling: AnyObject {
    var statusSummary: SyncStatusSummary { get }

    /// Goes up when any sync changes the events stored on this device.
    /// Events loaded earlier are out of date once this has moved.
    var remoteEventChangeCount: Int { get }

    /// Called after each saved page while history already on this device is
    /// being downloaded again.
    var onHistoryDownloadProgress: ((HistoryDownloadProgress) -> Void)? { get set }

    /// Progress of an unfinished download of history already on this device,
    /// or nil when there is nothing left to download again.
    func loadHistoryDownloadProgress() throws -> HistoryDownloadProgress?
    /// Makes the next refresh download every child's history again, as an
    /// update that adds a record type does.
    func requireHistoryDownload() throws

    func prepareForLaunch() async -> SyncStatusSummary
    func refreshAfterLocalWrite() async -> SyncStatusSummary
    func refreshForeground() async -> SyncStatusSummary
    func forceFullRefresh() async -> SyncStatusSummary
    func refreshAfterRemoteNotification() async -> SyncStatusSummary
    func pendingInvites(for childID: UUID) -> [CloudKitPendingInvite]
    func consumeRemoteCaregiverEventChanges() -> [RemoteCaregiverEventChange]
    func prepareShare(for childID: UUID) async throws -> CloudKitSharePresentation
    func removeParticipant(membership: Membership) async throws
    func loadPendingChangeCounts() throws -> [SyncRecordType: Int]
    func leaveShare(childID: UUID) async throws
    func hardDeleteChildCloudData(childID: UUID) async throws
}

extension CloudKitSyncEngine: CloudKitSyncControlling {}
