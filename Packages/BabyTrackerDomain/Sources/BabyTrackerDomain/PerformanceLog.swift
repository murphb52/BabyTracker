import Foundation

/// Writes timings to the in-app log, so slow work can be found on a real phone
/// with real data.
public enum PerformanceLog {
    public static func measure<Result>(
        _ name: String,
        _ work: () throws -> Result
    ) rethrows -> Result {
        let timer = StepTimer()
        defer { record("\(name): \(timer.summary)") }
        return try work()
    }

    /// The entry is added on a later turn of the main actor. Some timed work
    /// runs while SwiftUI builds a view, and changing the observable log there
    /// would make that view depend on it.
    public static func record(_ message: String) {
        Task { @MainActor in
            AppLogger.shared.log(.info, category: "Performance", message)
        }
    }
}
