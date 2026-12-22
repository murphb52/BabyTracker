import CloudKit
import Foundation

public struct SyncAnchor: Equatable, Sendable {
    public let databaseScope: CKDatabase.Scope
    public let zoneID: CKRecordZone.ID?
    public let tokenData: Data?
    public let lastSyncAt: Date?
    /// Identifies the record types the app could read when it saved `tokenData`.
    /// Nil when that wasn't recorded.
    public let recordTypesIdentifier: String?
    /// How many records have arrived so far while history that was already on
    /// this device is downloaded again. Nil when no such download is unfinished.
    public let historyDownloadRecordCount: Int?

    public init(
        databaseScope: CKDatabase.Scope,
        zoneID: CKRecordZone.ID? = nil,
        tokenData: Data? = nil,
        lastSyncAt: Date? = nil,
        recordTypesIdentifier: String? = nil,
        historyDownloadRecordCount: Int? = nil
    ) {
        self.databaseScope = databaseScope
        self.zoneID = zoneID
        self.tokenData = tokenData
        self.lastSyncAt = lastSyncAt
        self.recordTypesIdentifier = recordTypesIdentifier
        self.historyDownloadRecordCount = historyDownloadRecordCount
    }
}
