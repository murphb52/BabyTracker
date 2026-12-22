import Foundation

public enum SyncRecordType: String, CaseIterable, Equatable, Sendable {
    case child
    case user
    case membership
    case breastFeedEvent
    case bottleFeedEvent
    case foodEvent
    case foodPreset
    case sleepEvent
    case nappyEvent
    case bathEvent
    case medicationEvent
}
