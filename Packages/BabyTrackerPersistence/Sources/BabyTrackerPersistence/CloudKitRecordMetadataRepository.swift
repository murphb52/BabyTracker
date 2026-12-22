import CloudKit
import Foundation

@MainActor
public protocol CloudKitRecordMetadataRepository: AnyObject {
    func loadSystemFields(
        for recordID: CKRecord.ID,
        databaseScope: CKDatabase.Scope
    ) throws -> Data?
    func saveSystemFields(
        _ systemFieldsData: Data,
        for recordID: CKRecord.ID,
        databaseScope: CKDatabase.Scope
    ) throws
    func deleteSystemFields(
        for recordID: CKRecord.ID,
        databaseScope: CKDatabase.Scope
    ) throws
    /// How many of the zone's records this device has seen.
    func countRecords(
        in zoneID: CKRecordZone.ID,
        databaseScope: CKDatabase.Scope
    ) throws -> Int
}
