import BabyTrackerDomain
import Foundation
import Observation

/// Decides when the history download screen is showing and what it says.
///
/// Only `show(_:)` opens the screen. Syncs run while people are using the app,
/// so once it has been skipped or closed they must not bring it back.
@MainActor
@Observable
public final class HistoryDownloadPresenter {
    /// Nil when the screen isn't showing.
    public private(set) var state: HistoryDownloadState?

    @ObservationIgnored private var runningSyncCount = 0

    public init() {}

    /// Keeps the phone awake only while there is progress to wait for.
    public var shouldKeepScreenAwake: Bool {
        state?.phase == .downloading
    }

    func show(_ progress: HistoryDownloadProgress) {
        state = HistoryDownloadState(phase: .downloading, fractionCompleted: progress.fractionCompleted)
    }

    func skip() {
        state = nil
    }

    func update(_ progress: HistoryDownloadProgress) {
        guard state != nil else {
            return
        }

        show(progress)
    }

    func syncStarted() {
        runningSyncCount += 1
        state?.phase = .downloading
    }

    /// - Parameter unfinishedProgress: What is still left to download, or nil
    ///   if it all arrived.
    func syncFinished(unfinishedProgress: HistoryDownloadProgress?, isAccountUnavailable: Bool) {
        runningSyncCount -= 1

        guard unfinishedProgress != nil, !isAccountUnavailable else {
            state = nil
            return
        }

        // Coming back to the app starts a new sync before the interrupted one
        // reports its failure. That new sync carries the download on.
        if runningSyncCount == 0 {
            state?.phase = .stopped
        }
    }
}
