import BabyTrackerPersistence
import CloudKit
import Foundation

/// In-memory test double for CloudKitRecordMetadataRepository.
/// Stores CloudKit system fields keyed by record ID and database scope.
@MainActor
final class InMemoryCloudKitRecordMetadataRepository: CloudKitRecordMetadataRepository {
    private var systemFields: [String: Data] = [:]

    func loadSystemFields(
        for recordID: CKRecord.ID,
        databaseScope: CKDatabase.Scope
    ) throws -> Data? {
        systemFields[key(for: recordID, scope: databaseScope)]
    }

    func saveSystemFields(
        _ systemFieldsData: Data,
        for recordID: CKRecord.ID,
        databaseScope: CKDatabase.Scope
    ) throws {
        systemFields[key(for: recordID, scope: databaseScope)] = systemFieldsData
    }

    func deleteSystemFields(
        for recordID: CKRecord.ID,
        databaseScope: CKDatabase.Scope
    ) throws {
        systemFields.removeValue(forKey: key(for: recordID, scope: databaseScope))
    }

    func countRecords(
        in zoneID: CKRecordZone.ID,
        databaseScope: CKDatabase.Scope
    ) throws -> Int {
        let zoneSuffix = keySuffix(for: zoneID, scope: databaseScope)
        return systemFields.keys.filter { $0.hasSuffix(zoneSuffix) }.count
    }

    private func key(for recordID: CKRecord.ID, scope: CKDatabase.Scope) -> String {
        recordID.recordName + keySuffix(for: recordID.zoneID, scope: scope)
    }

    private func keySuffix(for zoneID: CKRecordZone.ID, scope: CKDatabase.Scope) -> String {
        let scopeString = scope == .shared ? "shared" : "private"
        return "-\(zoneID.zoneName)-\(scopeString)"
    }
}
