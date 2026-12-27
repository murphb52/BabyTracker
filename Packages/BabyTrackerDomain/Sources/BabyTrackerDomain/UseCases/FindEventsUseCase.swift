import Foundation

/// Lists individual events, newest first.
@MainActor
public struct FindEventsUseCase: UseCase {
    public struct Input {
        public let events: [BabyEvent]
        public let kinds: Set<BabyEventKind>
        public let range: EventDateRange?
        public let searchText: String?
        public let searchesNotes: Bool
        public let limit: Int

        public init(
            events: [BabyEvent],
            kinds: Set<BabyEventKind>,
            range: EventDateRange? = nil,
            searchText: String? = nil,
            searchesNotes: Bool = true,
            limit: Int = FindEventsUseCase.maximumLimit
        ) {
            self.events = events
            self.kinds = kinds
            self.range = range
            self.searchText = searchText
            self.searchesNotes = searchesNotes
            self.limit = limit
        }
    }

    public struct Output: Equatable {
        public let events: [BabyEvent]
        /// How many matched before `limit` was applied.
        public let totalMatchCount: Int
    }

    public nonisolated static let maximumLimit = 100

    public init() {}

    public func execute(_ input: Input) throws -> Output {
        let searchText = input.searchText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let matches = input.events
            .filter { event in
                !event.metadata.isDeleted
                    && input.kinds.contains(event.kind)
                    && input.range?.contains(event.metadata.occurredAt) != false
                    && (searchText.isEmpty || matches(event, searchText, input.searchesNotes))
            }
            .sorted { $0.metadata.occurredAt > $1.metadata.occurredAt }
        let limit = min(max(1, input.limit), Self.maximumLimit)

        return Output(events: Array(matches.prefix(limit)), totalMatchCount: matches.count)
    }

    private func matches(_ event: BabyEvent, _ searchText: String, _ searchesNotes: Bool) -> Bool {
        let name: String? = switch event {
        case let .food(food): food.foodName
        case let .medication(dose): dose.medicineName
        case .bath, .breastFeed, .bottleFeed, .sleep, .nappy: nil
        }
        if name?.localizedStandardContains(searchText) == true {
            return true
        }
        return searchesNotes && event.metadata.notes.localizedStandardContains(searchText)
    }
}
