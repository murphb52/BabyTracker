import Foundation
import SwiftData

/// A stored model whose upload state is tracked by `SwiftDataSyncStateRepository`.
///
/// Each model supplies its own predicates because SwiftData can't resolve a
/// `#Predicate` written against a protocol's properties.
protocol SyncTrackedModel: PersistentModel {
    var syncStateRawValue: String { get set }
    var lastSyncedAt: Date? { get set }
    var lastSyncErrorCode: String? { get set }
    var syncReference: SyncRecordReference { get }

    static func matching(id: UUID) -> Predicate<Self>
    static func notInSyncState(_ rawValue: String) -> Predicate<Self>
    static var mostRecentlySyncedFirst: SortDescriptor<Self> { get }
}
