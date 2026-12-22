import SwiftUI

public struct HistoryDownloadView: View {
    let state: HistoryDownloadState
    let retryAction: () -> Void
    let skipAction: () -> Void

    private let symbolNames = [
        "icloud.and.arrow.down.fill",
        "clock.arrow.circlepath",
        "calendar",
    ]

    public init(
        state: HistoryDownloadState,
        retryAction: @escaping () -> Void,
        skipAction: @escaping () -> Void
    ) {
        self.state = state
        self.retryAction = retryAction
        self.skipAction = skipAction
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                AnimatedSymbolSceneView(symbolNames: symbolNames)

                VStack(alignment: .leading, spacing: 12) {
                    Text(state.title)
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)

                    Text(state.message)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }

                progressSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 32)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            buttons
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(Color(.systemGroupedBackground))
        }
        .background(Color(.systemGroupedBackground))
        .accessibilityIdentifier("history-download-screen")
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: state.fractionCompleted)
                .accessibilityLabel("History download")
                .accessibilityValue(state.progressText)

            Text(state.progressText)
                .font(.headline)
                .monospacedDigit()
                .accessibilityHidden(true)

            if state.phase == .downloading {
                Text("Keep Nest open. Your screen will stay on until this finishes.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            if state.phase == .stopped {
                OnboardingPrimaryButton(title: "Try Again", action: retryAction)
                    .accessibilityIdentifier("history-download-retry-button")
            }

            Button(action: skipAction) {
                Text("Use Nest While This Finishes")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
                .accessibilityIdentifier("history-download-skip-button")

            Text("New events will reach other caregivers once the download is done.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}

#Preview("Starting") {
    HistoryDownloadView(
        state: HistoryDownloadState(phase: .downloading, fractionCompleted: 0),
        retryAction: {},
        skipAction: {}
    )
}

#Preview("Downloading") {
    HistoryDownloadView(
        state: HistoryDownloadState(phase: .downloading, fractionCompleted: 0.6),
        retryAction: {},
        skipAction: {}
    )
}

#Preview("Stopped") {
    HistoryDownloadView(
        state: HistoryDownloadState(phase: .stopped, fractionCompleted: 0.6),
        retryAction: {},
        skipAction: {}
    )
}
