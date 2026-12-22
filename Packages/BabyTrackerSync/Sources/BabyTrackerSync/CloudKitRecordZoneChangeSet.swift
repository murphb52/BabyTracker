import CloudKit
import Foundation

public struct CloudKitRecordZoneDeletion: Sendable {
    public let recordID: CKRecord.ID
    public let recordType: String

    public init(recordID: CKRecord.ID, recordType: String) {
        self.recordID = recordID
        self.recordType = recordType
    }
}

/// One page of changes in a record zone.
public struct CloudKitRecordZoneChangeSet: Sendable {
    public let modifiedRecords: [CKRecord]
    /// Records CloudKit reported as changed but couldn't deliver in this page.
    public let failedRecordIDs: [CKRecord.ID]
    public let deletions: [CloudKitRecordZoneDeletion]
    public let tokenData: Data?
    public let moreComing: Bool

    public init(
        modifiedRecords: [CKRecord],
        failedRecordIDs: [CKRecord.ID] = [],
        deletions: [CloudKitRecordZoneDeletion],
        tokenData: Data?,
        moreComing: Bool
    ) {
        self.modifiedRecords = modifiedRecords
        self.failedRecordIDs = failedRecordIDs
        self.deletions = deletions
        self.tokenData = tokenData
        self.moreComing = moreComing
    }
}
