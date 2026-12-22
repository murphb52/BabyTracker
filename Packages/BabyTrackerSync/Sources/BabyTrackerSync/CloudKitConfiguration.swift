import CloudKit
import Foundation

public enum CloudKitConfiguration {
    public static let containerIdentifier = "iCloud.com.adappt.BabyTracker"
    public static let childRecordType = "Child"
    public static let userRecordType = "UserIdentity"
    public static let membershipRecordType = "Membership"
    public static let breastFeedRecordType = "BreastFeedEvent"
    public static let bottleFeedRecordType = "BottleFeedEvent"
    public static let foodRecordType = "FoodEvent"
    public static let foodPresetRecordType = "FoodPreset"
    public static let sleepRecordType = "SleepEvent"
    public static let nappyRecordType = "NappyEvent"
    public static let bathRecordType = "BathEvent"
    public static let medicationRecordType = "MedicationEvent"

    /// Every record type the sync engine reads from a child's zone. Pulls skip
    /// any type missing from this list.
    static let syncedRecordTypes = [
        childRecordType,
        userRecordType,
        membershipRecordType,
        breastFeedRecordType,
        bottleFeedRecordType,
        foodRecordType,
        foodPresetRecordType,
        sleepRecordType,
        nappyRecordType,
        bathRecordType,
        medicationRecordType,
    ]

    static let syncedRecordTypesIdentifier = syncedRecordTypes.sorted().joined(separator: ",")

    public static func container() -> CKContainer {
        CKContainer(identifier: containerIdentifier)
    }
}
