import BabyTrackerDomain
import Foundation

/// Logs the longest time the main thread was blocked while something happened.
///
/// Step timings miss the time SwiftUI spends updating the screen, which the
/// person using the app feels just the same.
@MainActor
final class MainThreadStallMonitor {
    private static let checkInterval: Duration = .milliseconds(20)
    /// Shorter stalls are hard to notice, so they are left out of the log.
    private static let shortestLoggedStall: Duration = .milliseconds(100)

    private let clock = ContinuousClock()
    /// Past this, the app was most likely suspended rather than busy.
    private let longestPlausibleStall: Duration
    private let report: @MainActor (String) -> Void
    private var task: Task<Void, Never>?
    private var end: ContinuousClock.Instant?

    init(
        longestPlausibleStall: Duration = .seconds(10),
        report: @escaping @MainActor (String) -> Void = { PerformanceLog.record($0) }
    ) {
        self.longestPlausibleStall = longestPlausibleStall
        self.report = report
    }

    /// Call before the work begins. The time is taken here, because the task
    /// can't run until any blocking work after this call has finished.
    func start(_ activity: String) {
        stop()

        let startedAt = clock.now
        task = Task { @MainActor [weak self] in
            await self?.watch(activity, from: startedAt)
        }
    }

    /// Keeps watching for `delay`, to include the screen update that follows.
    func finish(after delay: Duration) {
        end = clock.now + delay
    }

    func stop() {
        task?.cancel()
        task = nil
        end = nil
    }

    private func watch(_ activity: String, from startedAt: ContinuousClock.Instant) async {
        var expectedWake = startedAt
        var longestStall: Duration = .zero

        while !Task.isCancelled {
            let now = clock.now
            let stall = now - expectedWake
            if stall < longestPlausibleStall {
                longestStall = max(longestStall, stall)
            }

            if let end, now >= end {
                if longestStall >= Self.shortestLoggedStall {
                    report("Main thread blocked for \(longestStall.wholeMilliseconds) ms during \(activity)")
                }
                return
            }

            expectedWake = now + Self.checkInterval
            try? await Task.sleep(until: expectedWake, clock: clock)
        }
    }
}
