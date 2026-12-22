import Foundation
import SwiftData

public final class BabyTrackerModelStore {
    public let modelContainer: ModelContainer
    @MainActor private var isBatchingChanges = false

    public init(isStoredInMemoryOnly: Bool = false) throws {
        let schema = Schema([
            StoredUserIdentity.self,
            StoredChild.self,
            StoredMembership.self,
            StoredBreastFeedEvent.self,
            StoredBottleFeedEvent.self,
            StoredFoodEvent.self,
            StoredSleepEvent.self,
            StoredNappyEvent.self,
            StoredBathEvent.self,
            StoredMedicationEvent.self,
            StoredFoodPreset.self,
            StoredCloudKitRecordMetadata.self,
            StoredSyncAnchor.self,
        ])
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: isStoredInMemoryOnly
        )

        self.modelContainer = try ModelContainer(
            for: schema,
            configurations: [configuration]
        )
    }

    /// Runs `work` with every repository save held back, then saves once.
    ///
    /// Each save is a disk commit, so applying a page of several hundred
    /// synced records one save at a time dominated the cost of a pull.
    /// Changes made before an error are still saved, as they would be
    /// without batching.
    @MainActor
    func performBatch(_ work: () throws -> Void) throws {
        guard !isBatchingChanges else {
            try work()
            return
        }

        isBatchingChanges = true
        let result = Result { try work() }
        isBatchingChanges = false

        try saveChanges()
        try result.get()
    }

    @MainActor
    func saveChanges() throws {
        guard !isBatchingChanges, modelContainer.mainContext.hasChanges else {
            return
        }

        try modelContainer.mainContext.save()
    }
}
