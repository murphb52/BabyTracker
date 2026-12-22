@testable import BabyTrackerFeature
import Foundation
import Testing

@MainActor
struct MainThreadStallMonitorTests {
    @Test
    func reportsWorkThatBlocksTheMainThreadStraightAfterStarting() async throws {
        let report = ReportSpy()
        // Other tests share the main thread, so on a busy machine the monitor
        // can wait far longer for its turn than the app ever would.
        let monitor = MainThreadStallMonitor(longestPlausibleStall: .seconds(600)) { report.messages.append($0) }

        monitor.start("a save")
        blockMainThread(for: 0.15)
        monitor.finish(after: .zero)
        try await report.waitForMessage()

        #expect(report.messages.count == 1)
        #expect(report.messages.first?.hasSuffix("ms during a save") == true)
    }

    @Test
    func stoppingReportsNothing() async throws {
        let report = ReportSpy()
        let monitor = MainThreadStallMonitor { report.messages.append($0) }

        monitor.start("a save")
        blockMainThread(for: 0.15)
        monitor.stop()
        try await Task.sleep(for: .milliseconds(60))

        #expect(report.messages.isEmpty)
    }

    private func blockMainThread(for seconds: TimeInterval) {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {}
    }

    @MainActor
    private final class ReportSpy {
        var messages: [String] = []

        func waitForMessage() async throws {
            let deadline = ContinuousClock.now + .seconds(60)
            while messages.isEmpty, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }
}
