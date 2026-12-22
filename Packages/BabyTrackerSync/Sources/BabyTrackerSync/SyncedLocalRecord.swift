import BabyTrackerDomain

/// The local value a CloudKit record is built from.
enum SyncedLocalRecord: Equatable {
    case child(Child)
    case user(UserIdentity)
    case membership(Membership)
    case event(BabyEvent)
    case foodPreset(FoodPreset)
}
