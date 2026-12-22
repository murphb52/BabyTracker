import Foundation

/// What the history download screen shows.
public struct HistoryDownloadState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case downloading
        /// The download stopped before it finished and needs another try.
        case stopped
    }

    public var phase: Phase
    public var fractionCompleted: Double

    public init(phase: Phase, fractionCompleted: Double) {
        self.phase = phase
        self.fractionCompleted = fractionCompleted
    }

    public var title: String {
        switch phase {
        case .downloading:
            "Updating your history"
        case .stopped:
            "The download stopped"
        }
    }

    public var message: String {
        switch phase {
        case .downloading:
            "Nest needs to download your history from iCloud again after an update. Everything you've logged is safe."
        case .stopped:
            "Check your internet connection, then try again. Nest will carry on from where it left off."
        }
    }

    public var progressText: String {
        "About \(Int((fractionCompleted * 100).rounded(.down)))%"
    }
}
