import BabyTrackerFeature
import BabyTrackerLiveActivities
import SwiftUI
import UIKit

struct AppRootView: View {
    @State private var model: AppModel
    private let scheduleBackgroundRefresh: @MainActor () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(accentColorHexKey) private var accentColorHex: String = accentColorHexDefault
    @AppStorage(debugOptionsUnlockedKey) private var areDebugOptionsVisible = false

    init(container: AppContainer) {
        _model = State(initialValue: container.appModel)
        let scheduler = container.backgroundRefreshScheduler
        scheduleBackgroundRefresh = { scheduler.scheduleNext() }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let shareAcceptanceLoadingState = model.shareAcceptanceLoadingState {
                    ShareAcceptanceLoadingView(
                        state: shareAcceptanceLoadingState,
                        continueAction: model.continueAfterAcceptingSharedChild
                    )
                        .toolbar(.hidden, for: .navigationBar)
                } else if let historyDownloadState = model.historyDownload.state {
                    HistoryDownloadView(
                        state: historyDownloadState,
                        retryAction: model.retryHistoryDownload,
                        skipAction: model.skipHistoryDownloadScreen
                    )
                        .toolbar(.hidden, for: .navigationBar)
                } else {
                    switch model.route {
                    case .loading:
                        ProgressView("Loading profile…")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .toolbar(.hidden, for: .navigationBar)
                    case .identityOnboarding:
                        IdentityOnboardingView(model: model)
                            .toolbar(.hidden, for: .navigationBar)
                    case .noChildren:
                        NoChildrenView(model: model)
                            .toolbar(.hidden, for: .navigationBar)
                    case .childPicker:
                        ChildPickerView(model: model)
                            .navigationTitle("Nest")
                    case .childProfile:
                        ChildWorkspaceTabView(model: model)
                    }
                }
            }
        }
        // Reset the stack when the app moves between top-level flows so stale
        // detail screens do not remain visible above a new root route.
        .id("\(String(describing: model.route))-\(model.navigationResetToken)")
        // The interactive onboarding is presented as a full-screen cover so it
        // persists across the route changes that occur when the user creates
        // their profile and first child during setup.
        .fullScreenCover(isPresented: Binding(
            get: { model.isInteractiveOnboardingActive },
            set: { model.isInteractiveOnboardingActive = $0 }
        )) {
            InteractiveOnboardingView(model: model)
        }
        .overlay(alignment: .top) {
            ZStack(alignment: .topTrailing) {
                if let errorMessage = model.errorMessage {
                    ErrorBannerView(
                        message: errorMessage,
                        dismissAction: model.dismissError
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }

                // The download screen shows its own progress and errors.
                if let syncBannerState = model.syncBannerState, model.historyDownload.state == nil {
                    SyncIndicatorView(state: syncBannerState)
                        .padding(.top, 8)
                        .padding(.trailing, 16)
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .bottom)),
                                removal: .opacity.combined(with: .move(edge: .bottom))
                            )
                        )
                }
            }
            .frame(maxWidth: .infinity, alignment: .topTrailing)
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: model.syncBannerState != nil)
        }
        .tint(Color(hex: accentColorHex))
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await model.refreshSyncStatus() }
            } else if newPhase == .background {
                model.appDidEnterBackground()
                scheduleBackgroundRefresh()
            }
        }
        .onChange(of: model.historyDownload.shouldKeepScreenAwake, initial: true) { _, shouldKeepScreenAwake in
            UIApplication.shared.isIdleTimerDisabled = shouldKeepScreenAwake
        }
        .onOpenURL { url in
            if isDebugOptionsDeepLink(url) {
                areDebugOptionsVisible = true
                return
            }

            guard let childID = FeedLiveActivityDeepLink.endSleepChildID(from: url) else {
                return
            }

            model.selectChild(id: childID)
            model.requestSleepSheetPresentation()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let transientMessage = model.transientMessage {
                    TransientMessageBannerView(message: transientMessage)
                        .padding(.horizontal, 16)
                }

                if let undoDeleteMessage = model.undoDeleteMessage {
                    UndoBannerView(
                        message: undoDeleteMessage,
                        undoAction: model.undoLastDeletedEvent
                    )
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 8)
        }
    }
}

#Preview {
    AppRootView(container: .preview)
}
