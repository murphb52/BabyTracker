import BabyTrackerDomain

enum AssistantKindText {
    static func name(_ kind: BabyEventKind) -> String {
        switch kind {
        case .bath: "baths"
        case .breastFeed: "breast feeds"
        case .bottleFeed: "bottle feeds"
        case .food: "food"
        case .sleep: "sleep"
        case .nappy: "nappies"
        case .medication: "medicines"
        }
    }

    /// In the app's usual order, so the wording doesn't change between runs.
    static func list(_ kinds: Set<BabyEventKind>) -> String {
        BabyEventKind.allCases
            .filter { kinds.contains($0) }
            .map(name)
            .formatted(.list(type: .and))
    }
}
