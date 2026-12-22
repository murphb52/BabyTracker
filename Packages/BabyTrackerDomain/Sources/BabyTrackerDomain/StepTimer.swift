import Foundation

/// Times the steps of one piece of work, for the performance log.
public struct StepTimer {
    private let clock = ContinuousClock()
    private let start: ContinuousClock.Instant
    private var steps: [(name: String, duration: Duration)] = []

    public init() {
        start = clock.now
    }

    public mutating func measure<Result>(
        _ step: String,
        _ work: () throws -> Result
    ) rethrows -> Result {
        let stepStart = clock.now
        defer { steps.append((step, clock.now - stepStart)) }
        return try work()
    }

    /// For example "34 ms (history 12, week strip 2)".
    public var summary: String {
        let total = "\(start.duration(to: clock.now).wholeMilliseconds) ms"
        guard !steps.isEmpty else { return total }

        let breakdown = steps
            .map { "\($0.name) \($0.duration.wholeMilliseconds)" }
            .joined(separator: ", ")
        return "\(total) (\(breakdown))"
    }
}
