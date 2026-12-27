import Foundation

/// Pairs each event of one kind with the next event of another, such as each
/// bottle with the sleep that followed it.
@MainActor
public struct RelateEventsUseCase: UseCase {
    public struct Input {
        public let events: [BabyEvent]
        public let firstKind: BabyEventKind
        public let secondKind: BabyEventKind
        public let range: EventDateRange
        public let withinMinutes: Int

        public init(
            events: [BabyEvent],
            firstKind: BabyEventKind,
            secondKind: BabyEventKind,
            range: EventDateRange,
            withinMinutes: Int
        ) {
            self.events = events
            self.firstKind = firstKind
            self.secondKind = secondKind
            self.range = range
            self.withinMinutes = withinMinutes
        }
    }

    /// Fewer pairs than this are too few to split into bands.
    public static let minimumPairsForBands = 6

    public init() {}

    public func execute(_ input: Input) throws -> EventRelationship {
        let events = input.events.filter { !$0.metadata.isDeleted }
        // A sleep in progress has no end to measure a delay from.
        let firsts = events
            .filter { $0.kind == input.firstKind && input.range.contains($0.metadata.occurredAt) }
            .compactMap { event in event.queryEnd.map { (event: event, end: $0) } }
            .sorted { $0.end < $1.end }
        let seconds = events
            .filter { $0.kind == input.secondKind }
            .sorted { $0.queryStart < $1.queryStart }

        var pairs: [EventRelationship.Pair] = []
        var secondIndex = 0
        for (index, first) in firsts.enumerated() {
            while secondIndex < seconds.count,
                  seconds[secondIndex].queryStart < first.end || seconds[secondIndex].id == first.event.id {
                secondIndex += 1
            }
            guard secondIndex < seconds.count else { break }
            let second = seconds[secondIndex]

            // Only the latest first event before a second one is paired with
            // it, so one sleep is not credited to two bottles.
            if index + 1 < firsts.count, firsts[index + 1].end <= second.queryStart {
                continue
            }
            let delay = Int(second.queryStart.timeIntervalSince(first.end) / 60)
            guard delay <= input.withinMinutes else { continue }
            pairs.append(.init(first: first.event, second: second, delayMinutes: delay))
        }

        return EventRelationship(
            firstEventCount: firsts.count,
            pairs: pairs.reversed(),
            bands: bands(pairs)
        )
    }

    /// Splits pairs into up to three similar-sized bands. Equal values always
    /// stay in the same band.
    private func bands(_ pairs: [EventRelationship.Pair]) -> [EventRelationship.Band] {
        let sized = pairs
            .compactMap { pair in pair.first.sizeValue.map { (value: $0, pair: pair) } }
            .sorted { $0.value < $1.value }
        guard sized.count >= Self.minimumPairsForBands else { return [] }

        var bands: [EventRelationship.Band] = []
        var start = 0
        for boundary in [sized.count / 3, sized.count * 2 / 3, sized.count] {
            var end = max(boundary, start)
            while end > 0, end < sized.count, sized[end].value == sized[end - 1].value {
                end += 1
            }
            guard end > start else { continue }
            let members = sized[start..<end]
            let secondValues = members.compactMap(\.pair.second.sizeValue)
            bands.append(.init(
                lowestFirstValue: members.first?.value ?? 0,
                highestFirstValue: members.last?.value ?? 0,
                pairCount: members.count,
                averageSecondValue: average(secondValues),
                averageDelayMinutes: average(members.map(\.pair.delayMinutes)) ?? 0
            ))
            start = end
        }
        // A single band compares nothing.
        return bands.count > 1 ? bands : []
    }

    private func average(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }
}
