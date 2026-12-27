import BabyTrackerDomain

/// Suggestions for an empty chat, limited to kinds the caregiver has logged.
public enum AssistantStarterQuestions {
    static let limit = 4

    public static func make(loggedKinds: Set<BabyEventKind>) -> [String] {
        let candidates: [(Set<BabyEventKind>, String)] = [
            ([.bottleFeed], "Is my baby drinking more this week than last week?"),
            ([.bottleFeed, .sleep], "Do bigger bottles lead to longer sleeps?"),
            ([.medication], "When was the last medicine, and how many doses this week?"),
            ([.sleep], "Is this much sleep normal at this age?"),
            ([.food], "What new foods have we tried this month?"),
            ([.nappy], "How many wet nappies a day this week?"),
            ([.breastFeed], "How often is my baby breast feeding lately?"),
        ]
        return Array(
            candidates
                .filter { $0.0.isSubset(of: loggedKinds) }
                .map(\.1)
                .prefix(limit)
        )
    }
}
