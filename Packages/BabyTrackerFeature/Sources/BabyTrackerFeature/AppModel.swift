import BabyTrackerDomain
import BabyTrackerPersistence
import BabyTrackerSync
import Foundation
import Observation
import os

@MainActor
@Observable
public final class AppModel {
    public private(set) var route: AppRoute = .loading
    public private(set) var localUser: UserIdentity?
    public private(set) var activeChildren: [ChildSummary] = []
    public private(set) var archivedChildren: [ChildSummary] = []
    public private(set) var errorMessage: String?
    public private(set) var undoDeleteMessage: String?
    public private(set) var isLiveActivityEnabled: Bool
    public private(set) var isReminderNotificationsEnabled: Bool
    public private(set) var enabledEventKinds: Set<BabyEventKind>
    public private(set) var transientMessage: String?
    public private(set) var navigationResetToken: Int = 0
    public private(set) var shareAcceptanceLoadingState: ShareAcceptanceLoadingState?
    public private(set) var sleepSheetRequestToken: Int = 0
    public var selectedWorkspaceTab: ChildWorkspaceTab = .home
    public var shareSheetState: ShareSheetState?
    /// True while the interactive onboarding flow (new-user setup) is visible.
    /// Persists across route changes so the full-screen cover remains on screen
    /// during the user/child creation steps.
    public var isInteractiveOnboardingActive = false
    public private(set) var csvImportState: CSVImportState = .idle
    public private(set) var nestImportState: NestImportState = .idle
    public private(set) var dataExportState: DataExportState = .idle
    public private(set) var syncBannerState: SyncBannerState?
    public let historyDownload = HistoryDownloadPresenter()

    // MARK: - Flat profile data (replaces ChildProfileScreenState)

    /// All visible events for the currently selected child.
    public private(set) var events: [BabyEvent] = []
    /// The currently selected child.
    public private(set) var currentChild: Child?
    /// The local user's active membership for the current child.
    public private(set) var currentMembership: Membership?
    /// Currently running sleep session, if any.
    public private(set) var activeSleep: SleepEvent?
    /// Pre-built timeline day pages for the visible week.
    public private(set) var timelinePages: [TimelineDayGridPageState] = []
    /// Pre-built strip columns for the weekly overview.
    public private(set) var timelineStripColumns: [TimelineStripDayColumnViewState] = []
    /// Latest CloudKit sync status.
    public private(set) var cloudKitStatus: CloudKitStatusViewState = CloudKitStatusViewState(summary: SyncStatusSummary())
    /// All memberships for the current child (used by ChildProfileViewModel).
    public private(set) var memberships: [Membership] = []
    /// Users associated with each membership.
    public private(set) var membershipUsers: [UserIdentity] = []
    /// Pending CloudKit changes awaiting upload.
    public private(set) var pendingChanges: [PendingChangeSummaryItem] = []
    /// Pending share invites for the current child.
    public private(set) var pendingShareInvites: [PendingShareInviteViewState] = []
    /// The day currently visible in the timeline.
    public private(set) var timelineSelectedDay: Date = Calendar.autoupdatingCurrent.startOfDay(for: .now)
    /// The current timeline display mode (day vs. week).
    public private(set) var timelineDisplayMode: TimelineDisplayMode = .day
    /// The active event filter for the event history screen.
    public private(set) var activeEventFilter: EventFilter = .empty
    /// Pending medication reminder notifications for the current child.
    public private(set) var pendingMedicationReminders: [PendingMedicationReminder] = []
    /// Saved Food entries for the selected child, in the caregiver-defined order.
    public private(set) var foodPresets: [FoodPreset] = []

    /// Whether the assistant is set up. The chat itself lives elsewhere.
    public let assistantSetup: AssistantSetup

    private let logger = Logger(subsystem: "com.adappt.BabyTracker", category: "AppModel")
    private let childRepository: any ChildRepository
    private let userIdentityRepository: any UserIdentityRepository
    private let membershipRepository: any MembershipRepository
    private let childSelectionStore: any ChildSelectionStore
    private let eventRepository: EventRepository
    private let foodPresetRepository: any FoodPresetRepository
    private let syncEngine: any CloudKitSyncControlling
    private let liveActivityManager: any FeedLiveActivityManaging
    private let liveActivityPreferenceStore: any LiveActivityPreferenceStore
    private let reminderNotificationPreferenceStore: any ReminderNotificationPreferenceStore
    private let medicationReminderPreferenceStore: any MedicationReminderPreferenceStore
    private let eventVisibilityPreferenceStore: any EventVisibilityPreferenceStore
    private let localNotificationManager: any LocalNotificationManaging
    private let hapticFeedbackProvider: any HapticFeedbackProviding
    private let appReviewPromptStateStore: any AppReviewPromptStateStoring
    private let appReviewRequester: any AppReviewRequesting
    private let buildTimelineStripDatasetUseCase = BuildTimelineStripDatasetUseCase()
    private let buildTimelineDayGridDatasetUseCase = BuildTimelineDayGridDatasetUseCase()
    private let buildRemoteNotificationUseCase = BuildRemoteCaregiverNotificationUseCase()
    private let calendar = Calendar.autoupdatingCurrent
    private var storedReminderNotificationsEnabled: Bool
    private var hasReminderNotificationPermission: Bool
    private var timelineChildID: UUID?
    private var eventHistory: LoadedEventHistory?
    private var pendingUndoDeletedEvent: BabyEvent?
    private var undoDeleteTask: Task<Void, Never>?
    private var syncIndicatorDismissTask: Task<Void, Never>?
    private var transientMessageDismissTask: Task<Void, Never>?
    private let saveStallMonitor = MainThreadStallMonitor()
    private let syncStallMonitor = MainThreadStallMonitor()

    public init(
        childRepository: any ChildRepository,
        userIdentityRepository: any UserIdentityRepository,
        membershipRepository: any MembershipRepository,
        childSelectionStore: any ChildSelectionStore,
        eventRepository: EventRepository,
        foodPresetRepository: any FoodPresetRepository = InMemoryFoodPresetRepository(),
        syncEngine: any CloudKitSyncControlling,
        liveActivityManager: any FeedLiveActivityManaging = NoOpFeedLiveActivityManager(),
        liveActivityPreferenceStore: any LiveActivityPreferenceStore = InMemoryLiveActivityPreferenceStore(),
        reminderNotificationPreferenceStore: any ReminderNotificationPreferenceStore = InMemoryReminderNotificationPreferenceStore(),
        medicationReminderPreferenceStore: any MedicationReminderPreferenceStore = InMemoryMedicationReminderPreferenceStore(),
        eventVisibilityPreferenceStore: any EventVisibilityPreferenceStore = InMemoryEventVisibilityPreferenceStore(),
        localNotificationManager: any LocalNotificationManaging = NoOpLocalNotificationManager(),
        hapticFeedbackProvider: any HapticFeedbackProviding = NoOpHapticFeedbackProvider(),
        appReviewPromptStateStore: any AppReviewPromptStateStoring = NoOpAppReviewPromptStateStore(),
        appReviewRequester: any AppReviewRequesting = NoOpAppReviewRequester(),
        assistantSetup: AssistantSetup? = nil
    ) {
        self.assistantSetup = assistantSetup ?? .preview()
        self.childRepository = childRepository
        self.userIdentityRepository = userIdentityRepository
        self.membershipRepository = membershipRepository
        self.childSelectionStore = childSelectionStore
        self.eventRepository = eventRepository
        self.foodPresetRepository = foodPresetRepository
        self.syncEngine = syncEngine
        self.liveActivityManager = liveActivityManager
        self.liveActivityPreferenceStore = liveActivityPreferenceStore
        self.reminderNotificationPreferenceStore = reminderNotificationPreferenceStore
        self.medicationReminderPreferenceStore = medicationReminderPreferenceStore
        self.eventVisibilityPreferenceStore = eventVisibilityPreferenceStore
        self.localNotificationManager = localNotificationManager
        self.hapticFeedbackProvider = hapticFeedbackProvider
        self.appReviewPromptStateStore = appReviewPromptStateStore
        self.appReviewRequester = appReviewRequester
        self.isLiveActivityEnabled = liveActivityPreferenceStore.isLiveActivityEnabled
        let storedReminderNotificationsEnabled = reminderNotificationPreferenceStore.isReminderNotificationsEnabled
        self.storedReminderNotificationsEnabled = storedReminderNotificationsEnabled
        self.hasReminderNotificationPermission = true
        self.isReminderNotificationsEnabled = storedReminderNotificationsEnabled
        let storedEnabledEventKinds = eventVisibilityPreferenceStore.enabledEventKinds
        self.enabledEventKinds = storedEnabledEventKinds.isEmpty ? Set(BabyEventKind.allCases) : storedEnabledEventKinds
        syncEngine.onHistoryDownloadProgress = { [historyDownload] progress in
            historyDownload.update(progress)
        }
    }

    public func load(performLaunchSync: Bool = true) {
        refresh(selecting: nil)
        rescheduleAllDriftNotifications()
        Task { @MainActor in
            await refreshReminderNotificationAuthorization()
            await refreshPendingMedicationReminders()
        }

        guard performLaunchSync else {
            return
        }

        if let progress = unfinishedHistoryDownload() {
            historyDownload.show(progress)
        }

        Task { @MainActor in
            await runSyncRefresh { await self.syncEngine.prepareForLaunch() }
        }
    }

    public func dismissError() {
        errorMessage = nil
    }

    public func dismissShareSheet() {
        shareSheetState = nil
    }

    public func beginAcceptingSharedChild(childName: String?) {
        errorMessage = nil
        shareAcceptanceLoadingState = .syncing(childName: childName)
    }

    public func completeAcceptingSharedChild(childName: String?) {
        load(performLaunchSync: false)
        let resolvedChildName = currentChild?.name ?? childName
        shareAcceptanceLoadingState = .completed(childName: resolvedChildName)
    }

    public func continueAfterAcceptingSharedChild() {
        shareAcceptanceLoadingState = nil
        refresh(selecting: currentChild?.id ?? childSelectionStore.loadSelectedChildID())
        resetNavigationStack()
    }

    public func failAcceptingSharedChild(_ error: Error) {
        shareAcceptanceLoadingState = nil
        AppLogger.shared.log(.error, category: "CloudKitShare", "Failed to accept shared child: \(error)")
        setErrorMessage("Couldn't accept the shared child. \(resolveErrorMessage(for: error))")
    }

    public func requestSleepSheetPresentation() {
        // The sheet belongs to the main screens, which the download screen replaces.
        historyDownload.skip()
        sleepSheetRequestToken &+= 1
    }

    public func setLiveActivitiesEnabled(_ isEnabled: Bool) {
        guard isLiveActivityEnabled != isEnabled else {
            return
        }

        isLiveActivityEnabled = isEnabled
        liveActivityPreferenceStore.setLiveActivityEnabled(isEnabled)

        if isEnabled {
            refresh(selecting: childSelectionStore.loadSelectedChildID())
        } else {
            stopLiveActivity()
        }
    }

    public func isEventKindEnabled(_ kind: BabyEventKind) -> Bool {
        enabledEventKinds.contains(kind)
    }

    public func setEventKindEnabled(_ kind: BabyEventKind, isEnabled: Bool) {
        var updated = enabledEventKinds
        if isEnabled {
            updated.insert(kind)
        } else {
            // Refuse to disable the last enabled kind so the UI never has zero options.
            guard updated.count > 1, updated.contains(kind) else {
                return
            }
            updated.remove(kind)
        }

        guard updated != enabledEventKinds else {
            return
        }

        enabledEventKinds = updated
        eventVisibilityPreferenceStore.setEnabledEventKinds(updated)
        refresh(selecting: childSelectionStore.loadSelectedChildID())
    }

    @discardableResult
    public func setReminderNotificationsEnabled(_ isEnabled: Bool) async -> Bool {
        if storedReminderNotificationsEnabled == isEnabled {
            await refreshReminderNotificationAuthorization()
            return isReminderNotificationsEnabled == isEnabled
        }

        if isEnabled {
            let isAuthorized = await localNotificationManager.requestAuthorizationIfNeeded()
            hasReminderNotificationPermission = isAuthorized
            guard isAuthorized else {
                isReminderNotificationsEnabled = false
                return false
            }
        }

        storedReminderNotificationsEnabled = isEnabled
        reminderNotificationPreferenceStore.setReminderNotificationsEnabled(isEnabled)
        let isAuthorized = await localNotificationManager.isAuthorizedForNotifications()
        hasReminderNotificationPermission = isAuthorized
        isReminderNotificationsEnabled = storedReminderNotificationsEnabled && hasReminderNotificationPermission

        if isEnabled {
            await rescheduleAllDriftNotificationsAsync()
        } else {
            await cancelAllDriftNotificationsAsync()
        }
        return isReminderNotificationsEnabled == isEnabled
    }

    /// Requests notification permission if not yet determined. Returns `true` if
    /// notifications are authorized, `false` if the user has denied permission.
    public func requestMedicationReminderPermission() async -> Bool {
        await localNotificationManager.requestAuthorizationIfNeeded()
    }

    public func refreshReminderNotificationAuthorization() async {
        let isAuthorized = await localNotificationManager.isAuthorizedForNotifications()
        let previousValue = isReminderNotificationsEnabled

        hasReminderNotificationPermission = isAuthorized
        isReminderNotificationsEnabled = storedReminderNotificationsEnabled && hasReminderNotificationPermission

        guard previousValue != isReminderNotificationsEnabled else {
            return
        }

        if isReminderNotificationsEnabled {
            await rescheduleAllDriftNotificationsAsync()
        } else {
            await cancelAllDriftNotificationsAsync()
        }
    }

    public func refreshAfterShareSheet() {
        Task { @MainActor in
            await runSyncRefresh { await self.syncEngine.refreshForeground() }
        }
    }

    public func handleShareSheetSaveFailure(_ error: Error) {
        AppLogger.shared.log(
            .error,
            category: "CloudKitShare",
            "Failed to save iCloud share: \(error.localizedDescription)"
        )
        shareSheetState = nil
        setErrorMessage("Couldn't save the iCloud share. \(resolveErrorMessage(for: error))")
    }

    public func refreshSyncStatus() async {
        await runSyncRefresh { await self.syncEngine.refreshForeground() }
    }

    public func retryHistoryDownload() {
        Task { @MainActor in
            await refreshSyncStatus()
        }
    }

    public func skipHistoryDownloadScreen() {
        historyDownload.skip()
    }

    /// Downloads every child's history again, as an update that adds a record
    /// type does. Offered in Debug Options for testing.
    public func downloadHistoryAgain() {
        do {
            try syncEngine.requireHistoryDownload()
        } catch {
            setErrorMessage(resolveErrorMessage(for: error))
            return
        }

        guard let progress = unfinishedHistoryDownload() else {
            showTransientMessage("There's no synced history to download.")
            return
        }

        historyDownload.show(progress)
        resetNavigationStack()
        retryHistoryDownload()
    }

    private func unfinishedHistoryDownload() -> HistoryDownloadProgress? {
        do {
            return try syncEngine.loadHistoryDownloadProgress()
        } catch {
            AppLogger.shared.log(.error, category: "CloudKitSync", "Couldn't read history download progress: \(error)")
            return nil
        }
    }

    private func finishHistoryDownloadSync(with summary: SyncStatusSummary) {
        // Most syncs have no download screen to update, so skip the lookup.
        let isScreenShowing = historyDownload.state != nil
        historyDownload.syncFinished(
            unfinishedProgress: isScreenShowing ? unfinishedHistoryDownload() : nil,
            isAccountUnavailable: summary.isAccountUnavailable
        )
    }

    public func forceFullSyncRefresh() async {
        await runSyncRefresh(reloadingEvents: true) { await self.syncEngine.forceFullRefresh() }
    }

    public func refreshAfterRemoteNotification() async -> SyncStatusSummary {
        await refreshAfterRemoteNotification(isAppInBackground: false)
    }

    // `isAppInBackground` is retained to satisfy `BackgroundRefreshing`, but the
    // Live Activity is now reconciled on every successful refresh regardless of
    // foreground/background state — ActivityKit only lets us *start* an activity
    // while in the foreground, and updating a running one from the background is
    // always safe.
    public func refreshAfterRemoteNotification(
        isAppInBackground: Bool,
        timeout: Duration = backgroundRefreshTimeout
    ) async -> SyncStatusSummary {
        let work = Task { @MainActor in
            await self.syncAndReloadAfterRemoteNotification()
        }

        guard let summary = await backgroundRefreshSummary(from: work, within: timeout) else {
            logger.warning("Remote notification refresh exceeded its background deadline")
            AppLogger.shared.log(
                .warning,
                category: "CloudKitSync",
                "Remote notification refresh exceeded its background deadline"
            )
            return timedOutSummary()
        }

        return summary
    }

    private func syncAndReloadAfterRemoteNotification() async -> SyncStatusSummary {
        historyDownload.syncStarted()
        let summary = await syncEngine.refreshAfterRemoteNotification()
        await scheduleRemoteSyncNotificationIfNeeded()

        // Nothing arrived from CloudKit, so there is nothing new in the local
        // store to surface. Skipping the reload keeps background wake-ups off
        // the main actor, which is what iOS meters when deciding how often to
        // keep waking the app.
        if summary.didApplyRemoteChanges {
            refresh(selecting: childSelectionStore.loadSelectedChildID())
        }
        finishHistoryDownloadSync(with: summary)

        return summary
    }

    private func timedOutSummary() -> SyncStatusSummary {
        let lastKnown = syncEngine.statusSummary
        return SyncStatusSummary(
            state: .failed,
            pendingRecordCount: lastKnown.pendingRecordCount,
            lastSyncAt: lastKnown.lastSyncAt,
            lastErrorDescription: "Sync didn't finish in time."
        )
    }

    public func appDidEnterBackground() {
        synchronizeFeedLiveActivity()
        flushPendingChangesOnBackground()
    }

    /// Gives records still waiting in the outbox one more push as the app
    /// leaves the foreground. A write that never reaches CloudKit means the
    /// other caregiver's device is never notified at all, so it is worth
    /// spending the background transition on.
    private func flushPendingChangesOnBackground() {
        guard syncEngine.statusSummary.pendingRecordCount > 0 else {
            return
        }

        Task { @MainActor in
            _ = await self.syncEngine.refreshAfterLocalWrite()
        }
    }

    public func requestNotificationAuthorizationIfNeeded() {
        Task { @MainActor in
            _ = await localNotificationManager.requestAuthorizationIfNeeded()
        }
    }

    public func fetchPendingDriftNotifications() async -> [PendingDriftNotification] {
        await localNotificationManager.pendingDriftNotifications()
    }

    public func hardDeleteCurrentChild() {
        guard let currentChild, let currentMembership else { return }
        let childID = currentChild.id
        let childName = currentChild.name
        let intent: HardDeleteChildIntent
        do {
            intent = try HardDeleteChildUseCase()
                .execute(.init(membership: currentMembership))
        } catch {
            errorMessage = resolveErrorMessage(for: error)
            return
        }
        Task { @MainActor in
            var cloudDeleteError: Error?

            do {
                switch intent {
                case .deleteOwnedZone:
                    try await syncEngine.hardDeleteChildCloudData(childID: childID)
                case .leaveCaregiverShare:
                    try await syncEngine.leaveShare(childID: childID)
                }
            } catch {
                cloudDeleteError = error
                AppLogger.shared.log(.error, category: "CloudKitSync", "Hard delete cloud cleanup failed for child \(childID): \(error.localizedDescription)")
            }

            do {
                try childRepository.purgeChildData(id: childID)
                let nextSelectedChildID = try nextSelectedChildID(afterDeleting: childID)
                childSelectionStore.saveSelectedChildID(nextSelectedChildID)
                clearUndoDeleteState()
                showTransientMessage("\(childName) deleted")
                resetNavigationStack()
                refresh(selecting: nextSelectedChildID)
                if let cloudDeleteError {
                    errorMessage = "Local data was cleared, but iCloud cleanup failed: \(cloudDeleteError.localizedDescription)"
                }
            } catch {
                errorMessage = resolveErrorMessage(for: error)
                refresh(selecting: nil)
            }
        }
    }

    public func showOnboarding() {
        route = .identityOnboarding
    }

    public func dismissOnboarding() {
        refresh(selecting: currentChild?.id)
    }

    public func nukeAllData() {
        guard let localUser else { return }
        Task { @MainActor in
            let intent: NukeAllDataIntent
            do {
                intent = try NukeAllDataUseCase(
                    childRepository: childRepository,
                    membershipRepository: membershipRepository
                ).execute(.init(localUserID: localUser.id))
            } catch {
                AppLogger.shared.log(.error, category: "CloudKitSync", "Nuke: failed to resolve intent: \(error)")
                errorMessage = resolveErrorMessage(for: error)
                return
            }

            for childID in intent.caregiverChildIDs {
                do {
                    try await syncEngine.leaveShare(childID: childID)
                } catch {
                    AppLogger.shared.log(.error, category: "CloudKitSync", "Nuke: failed to leave share for child \(childID): \(error.localizedDescription)")
                }
            }
            for childID in intent.ownedChildIDs {
                do {
                    try await syncEngine.hardDeleteChildCloudData(childID: childID)
                } catch {
                    AppLogger.shared.log(.error, category: "CloudKitSync", "Nuke: failed to delete zone for child \(childID): \(error.localizedDescription)")
                }
            }

            do {
                try userIdentityRepository.resetAllData()
                try assistantSetup.reset()
                childSelectionStore.saveSelectedChildID(nil)
                clearUndoDeleteState()
                refresh(selecting: nil)
                playHaptic(.destructiveActionConfirmed)
            } catch {
                AppLogger.shared.log(.error, category: "CloudKitSync", "Nuke: failed to reset local data: \(error)")
                setErrorMessage(resolveErrorMessage(for: error))
                refresh(selecting: nil)
            }
        }
    }

    public func createLocalUser(displayName: String) {
        perform {
            _ = try CreateLocalUserUseCase(
                userIdentityRepository: userIdentityRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(displayName: displayName))
        }
    }

    @discardableResult
    public func updateLocalUserName(displayName: String) -> Bool {
        perform {
            _ = try UpdateLocalUserUseCase(
                userIdentityRepository: userIdentityRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
            .execute(.init(displayName: displayName))
        }
    }

    public func createChild(name: String, birthDate: Date?, imageData: Data? = nil) {
        let succeeded = perform {
            guard let localUser else { return }
            _ = try CreateChildUseCase(
                childRepository: childRepository,
                membershipRepository: membershipRepository,
                childSelectionStore: childSelectionStore,
                hapticFeedbackProvider: hapticFeedbackProvider
            ).execute(.init(name: name, birthDate: birthDate, localUser: localUser, imageData: imageData))
        }
        if succeeded { resetNavigationStack() }
    }

    public func updateCurrentChild(
        name: String,
        birthDate: Date?,
        imageData: Data? = nil,
        preferredFeedVolumeUnit: FeedVolumeUnit? = nil
    ) {
        perform {
            guard let currentChild, let currentMembership else { return }
            _ = try UpdateCurrentChildUseCase(
                childRepository: childRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    child: currentChild,
                    name: name,
                    birthDate: birthDate,
                    membership: currentMembership,
                    imageData: imageData,
                    preferredFeedVolumeUnit: preferredFeedVolumeUnit ?? currentChild.preferredFeedVolumeUnit
                ))
        }
    }

    public func archiveCurrentChild() {
        let succeeded = perform {
            guard let currentChild, let currentMembership else { return }
            let revokedCaregivers = try ArchiveChildUseCase(
                childRepository: childRepository,
                membershipRepository: membershipRepository,
                childSelectionStore: childSelectionStore,
                hapticFeedbackProvider: hapticFeedbackProvider
            ).execute(.init(
                child: currentChild,
                membership: currentMembership,
                currentSelectedChildID: childSelectionStore.loadSelectedChildID()
            ))
            for membership in revokedCaregivers {
                Task { @MainActor in
                    try? await syncEngine.removeParticipant(membership: membership)
                }
            }
        }
        if succeeded { resetNavigationStack() }
    }

    public func restoreChild(id: UUID) {
        perform {
            _ = try RestoreChildUseCase(
                childRepository: childRepository,
                childSelectionStore: childSelectionStore,
                hapticFeedbackProvider: hapticFeedbackProvider
            ).execute(.init(childID: id))
        }
    }

    public func selectChild(id: UUID) {
        selectChild(id: id, opensProfile: true)
    }

    public func quickSwitchChild(id: UUID) {
        selectChild(id: id, opensProfile: false)
    }

    public func quickSwitchToNextChild() {
        guard activeChildren.count > 1 else {
            return
        }

        let currentSelectedChildID = currentChild?.id ?? childSelectionStore.loadSelectedChildID()
        let currentIndex = activeChildren.firstIndex { summary in
            summary.child.id == currentSelectedChildID
        } ?? 0
        let nextIndex = activeChildren.index(after: currentIndex)
        let wrappedIndex = nextIndex == activeChildren.endIndex ? activeChildren.startIndex : nextIndex

        quickSwitchChild(id: activeChildren[wrappedIndex].child.id)
    }

    private func selectChild(id: UUID, opensProfile: Bool) {
        let currentSelectedChildID = childSelectionStore.loadSelectedChildID()
        let didChangeChild = currentSelectedChildID != id

        childSelectionStore.saveSelectedChildID(id)
        timelineChildID = id
        timelineSelectedDay = normalizedTimelineDay(for: .now)
        if didChangeChild {
            timelineDisplayMode = .day
            activeEventFilter = .empty
            if opensProfile {
                selectedWorkspaceTab = .profile
            }
            resetNavigationStack()
            showTransientMessage("Child changed.")
        }
        refresh(selecting: id)
        playHaptic(.selectionChanged)
    }

    public func showPreviousTimelineDay() {
        guard let previousDay = calendar.date(
            byAdding: .day,
            value: -1,
            to: timelineSelectedDay
        ) else {
            return
        }

        timelineSelectedDay = normalizedTimelineDay(for: previousDay)
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
    }

    public func showNextTimelineDay() {
        guard let nextDay = calendar.date(
            byAdding: .day,
            value: 1,
            to: timelineSelectedDay
        ) else {
            return
        }

        timelineSelectedDay = normalizedTimelineDay(for: nextDay)
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
    }

    public func jumpTimelineToToday() {
        timelineSelectedDay = normalizedTimelineDay(for: .now)
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
    }

    public func showTimelineDay(_ day: Date) {
        timelineSelectedDay = normalizedTimelineDay(for: day)
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
    }

    public func toggleTimelineDisplayMode() {
        timelineDisplayMode = timelineDisplayMode == .day ? .week : .day
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
        playHaptic(.selectionChanged)
    }

    public var eventFilter: EventFilter { activeEventFilter }

    public func updateEventFilter(_ filter: EventFilter) {
        activeEventFilter = filter
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
        playHaptic(.selectionChanged)
    }

    public func showChildPicker() {
        guard activeChildren.count > 1 else {
            return
        }

        route = .childPicker
    }

    public func presentShareSheet() {
        guard let currentChild, let currentMembership,
              ChildAccessPolicy.canPerform(.inviteCaregiver, membership: currentMembership),
              syncEngine.statusSummary.state != .failed else {
            return
        }

        Task { @MainActor in
            do {
                let presentation = try await syncEngine.prepareShare(
                    for: currentChild.id
                )
                shareSheetState = ShareSheetState(presentation: presentation)
                refresh(selecting: childSelectionStore.loadSelectedChildID())
                playHaptic(.actionSucceeded)
            } catch {
                AppLogger.shared.log(.error, category: "CloudKitShare", "prepareShare failed: \(error)")
                setErrorMessage(resolveErrorMessage(for: error))
            }
        }
    }

    public func removeCaregiver(membershipID: UUID) {
        guard let currentChild, let currentMembership else {
            return
        }

        perform {
            let removedMembership = try RemoveCaregiverUseCase(
                membershipRepository: membershipRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    membershipID: membershipID,
                    childID: currentChild.id,
                    actingMembership: currentMembership
                ))

            Task { @MainActor in
                do {
                    try await syncEngine.removeParticipant(membership: removedMembership)
                } catch {
                    AppLogger.shared.log(.error, category: "CloudKitShare", "removeParticipant failed for membership \(removedMembership.id): \(error)")
                }
                refresh(selecting: childSelectionStore.loadSelectedChildID())
            }
        }
    }

    public func leaveChildShare() {
        guard let currentChild, let currentMembership,
              currentMembership.role == .caregiver && currentMembership.status == .active else { return }
        let childID = currentChild.id
        let membership = currentMembership
        Task { @MainActor in
            do {
                // Push .removed membership to CloudKit before leaving so the owner's
                // device receives the status update and shows the caregiver in Past Access.
                let removedMembership = try membership.removed()
                try membershipRepository.saveMembership(removedMembership)
                _ = await syncEngine.refreshAfterLocalWrite()
                try await syncEngine.leaveShare(childID: childID)
                try childRepository.purgeChildData(id: childID)
                if childSelectionStore.loadSelectedChildID() == childID {
                    childSelectionStore.saveSelectedChildID(nil)
                }
                playHaptic(.actionSucceeded)
                resetNavigationStack()
            } catch {
                AppLogger.shared.log(.error, category: "CloudKitShare", "leaveChildShare failed for child \(childID): \(error)")
                setErrorMessage(resolveErrorMessage(for: error))
            }
            refresh(selecting: childSelectionStore.loadSelectedChildID())
        }
    }

    @discardableResult
    public func logBreastFeed(
        durationMinutes: Int,
        endTime: Date,
        side: BreastSide?,
        leftDurationSeconds: Int? = nil,
        rightDurationSeconds: Int? = nil
    ) -> Bool {
        performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try LogBreastFeedUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: currentChild.id,
                    localUserID: localUser.id,
                    durationMinutes: durationMinutes,
                    endTime: endTime,
                    side: side,
                    leftDurationSeconds: leftDurationSeconds,
                    rightDurationSeconds: rightDurationSeconds,
                    membership: currentMembership
                ))
            return event.id
        }
    }

    @discardableResult
    public func logBath(
        occurredAt: Date,
        usedShampoo: Bool,
        usedSoap: Bool
    ) -> Bool {
        performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try LogBathUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: currentChild.id,
                    localUserID: localUser.id,
                    occurredAt: occurredAt,
                    usedShampoo: usedShampoo,
                    usedSoap: usedSoap,
                    membership: currentMembership
                ))
            return event.id
        }
    }

    @discardableResult
    public func logMedication(
        occurredAt: Date,
        medicineName: String,
        amount: Double,
        unit: MedicationUnit,
        customUnitLabel: String?,
        reminder: MedicationReminderPreference? = nil
    ) -> Bool {
        guard let currentChild else { return false }
        let childID = currentChild.id
        let childName = currentChild.name
        let succeeded = performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try LogMedicationUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: childID,
                    localUserID: localUser.id,
                    occurredAt: occurredAt,
                    medicineName: medicineName,
                    amount: amount,
                    unit: unit,
                    customUnitLabel: customUnitLabel,
                    membership: currentMembership
                ))
            return event.id
        }
        if succeeded {
            Task { @MainActor in
                if let reminder {
                    await ScheduleMedicationReminderUseCase.execute(
                        input: .init(
                            childID: childID,
                            childName: childName,
                            medicineName: medicineName,
                            preference: reminder,
                            occurredAt: occurredAt
                        ),
                        notificationManager: localNotificationManager,
                        preferenceStore: medicationReminderPreferenceStore
                    )
                } else {
                    await CancelMedicationReminderUseCase.execute(
                        childID: childID,
                        medicineName: medicineName,
                        notificationManager: localNotificationManager
                    )
                }
                await refreshPendingMedicationReminders()
            }
        }
        return succeeded
    }

    @discardableResult
    public func logFood(
        occurredAt: Date,
        foodName: String,
        amount: Double,
        unit: FoodUnit,
        customUnitLabel: String?,
        saveAsPreset: Bool
    ) -> Bool {
        let didSaveEvent = performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership, let localUser else {
                throw ChildProfileValidationError.insufficientPermissions
            }
            let event = try LogFoodUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            ).execute(.init(
                childID: currentChild.id,
                localUserID: localUser.id,
                occurredAt: occurredAt,
                foodName: foodName,
                amount: amount,
                unit: unit,
                customUnitLabel: customUnitLabel,
                membership: currentMembership
            ))
            return event.id
        }

        guard didSaveEvent, saveAsPreset else { return didSaveEvent }
        guard saveFoodPreset(
            foodName: foodName,
            amount: amount,
            unit: unit,
            customUnitLabel: customUnitLabel
        ) else {
            transientMessage = "Food was logged, but the preset couldn't be saved."
            return true
        }
        return true
    }

    public func medicationReminderPreference(for medicineName: String) -> MedicationReminderPreference? {
        guard let childID = currentChild?.id else { return nil }
        return medicationReminderPreferenceStore.preference(for: medicineName, childID: childID)
    }

    public func cancelMedicationReminder(medicineName: String) {
        guard let childID = currentChild?.id else { return }
        Task { @MainActor in
            await CancelMedicationReminderUseCase.execute(
                childID: childID,
                medicineName: medicineName,
                notificationManager: localNotificationManager
            )
            await refreshPendingMedicationReminders()
        }
    }

    private func refreshPendingMedicationReminders() async {
        pendingMedicationReminders = await localNotificationManager.pendingMedicationReminderNotifications()
    }

    @discardableResult
    public func logBottleFeed(
        amountMilliliters: Int,
        occurredAt: Date,
        milkType: MilkType?
    ) -> Bool {
        performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try LogBottleFeedUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: currentChild.id,
                    localUserID: localUser.id,
                    amountMilliliters: amountMilliliters,
                    occurredAt: occurredAt,
                    milkType: milkType,
                    membership: currentMembership
                ))
            return event.id
        }
    }

    @discardableResult
    public func logNappy(
        type: NappyType,
        occurredAt: Date,
        peeVolume: NappyVolume? = nil,
        pooVolume: NappyVolume? = nil,
        pooColor: PooColor? = nil
    ) -> Bool {
        performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try LogNappyUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: currentChild.id,
                    localUserID: localUser.id,
                    type: type,
                    occurredAt: occurredAt,
                    peeVolume: peeVolume,
                    pooVolume: pooVolume,
                    pooColor: pooColor,
                    membership: currentMembership
                ))
            return event.id
        }
    }

    @discardableResult
    public func startSleep(startedAt: Date) -> Bool {
        let succeeded = performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try StartSleepUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: currentChild.id,
                    localUserID: localUser.id,
                    startedAt: startedAt,
                    membership: currentMembership
                ))
            return event.id
        }
        if succeeded {
            scheduleSleepDriftNotificationIfNeeded()
        }
        return succeeded
    }

    @discardableResult
    public func logSleep(startedAt: Date, endedAt: Date) -> Bool {
        performEventChange(onSuccess: handleSuccessfulEventLog) {
            guard let currentChild, let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            let event = try LogSleepUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    childID: currentChild.id,
                    localUserID: localUser.id,
                    startedAt: startedAt,
                    endedAt: endedAt,
                    membership: currentMembership
                ))
            return event.id
        }
    }

    @discardableResult
    public func endSleep(
        id: UUID,
        startedAt: Date,
        endedAt: Date
    ) -> Bool {
        let succeeded = performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            _ = try EndSleepUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    startedAt: startedAt,
                    endedAt: endedAt,
                    membership: currentMembership
                ))
            return id
        }
        if succeeded {
            cancelSleepDriftNotification()
            scheduleInactivityDriftNotificationIfNeeded()
        }
        return succeeded
    }

    @discardableResult
    public func updateBreastFeed(
        id: UUID,
        durationMinutes: Int,
        endTime: Date,
        side: BreastSide?,
        leftDurationSeconds: Int? = nil,
        rightDurationSeconds: Int? = nil
    ) -> Bool {
        performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            try UpdateBreastFeedUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    durationMinutes: durationMinutes,
                    endTime: endTime,
                    side: side,
                    leftDurationSeconds: leftDurationSeconds,
                    rightDurationSeconds: rightDurationSeconds,
                    membership: currentMembership
                ))
            return id
        }
    }

    @discardableResult
    public func updateBath(
        id: UUID,
        occurredAt: Date,
        usedShampoo: Bool,
        usedSoap: Bool
    ) -> Bool {
        performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            try UpdateBathUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    occurredAt: occurredAt,
                    usedShampoo: usedShampoo,
                    usedSoap: usedSoap,
                    membership: currentMembership
                ))
            return id
        }
    }

    @discardableResult
    public func updateMedication(
        id: UUID,
        occurredAt: Date,
        medicineName: String,
        amount: Double,
        unit: MedicationUnit,
        customUnitLabel: String?
    ) -> Bool {
        performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            try UpdateMedicationUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    occurredAt: occurredAt,
                    medicineName: medicineName,
                    amount: amount,
                    unit: unit,
                    customUnitLabel: customUnitLabel,
                    membership: currentMembership
                ))
            return id
        }
    }

    @discardableResult
    public func updateFood(
        id: UUID,
        occurredAt: Date,
        foodName: String,
        amount: Double,
        unit: FoodUnit,
        customUnitLabel: String?
    ) -> Bool {
        performEventChange {
            guard let currentMembership, let localUser else {
                throw ChildProfileValidationError.insufficientPermissions
            }
            try UpdateFoodUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            ).execute(.init(
                eventID: id,
                localUserID: localUser.id,
                occurredAt: occurredAt,
                foodName: foodName,
                amount: amount,
                unit: unit,
                customUnitLabel: customUnitLabel,
                membership: currentMembership
            ))
            return id
        }
    }

    @discardableResult
    public func updateBottleFeed(
        id: UUID,
        amountMilliliters: Int,
        occurredAt: Date,
        milkType: MilkType?
    ) -> Bool {
        performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            try UpdateBottleFeedUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    amountMilliliters: amountMilliliters,
                    occurredAt: occurredAt,
                    milkType: milkType,
                    membership: currentMembership
                ))
            return id
        }
    }

    @discardableResult
    public func updateNappy(
        id: UUID,
        type: NappyType,
        occurredAt: Date,
        peeVolume: NappyVolume? = nil,
        pooVolume: NappyVolume? = nil,
        pooColor: PooColor? = nil
    ) -> Bool {
        performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            try UpdateNappyUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    type: type,
                    occurredAt: occurredAt,
                    peeVolume: peeVolume,
                    pooVolume: pooVolume,
                    pooColor: pooColor,
                    membership: currentMembership
                ))
            return id
        }
    }

    public func sleepStartSuggestions() -> [(label: String, date: Date)] {
        guard let currentChild else { return [] }
        let timeline = PerformanceLog.measure("Sleep start suggestions") {
            (try? eventRepository.loadTimeline(for: currentChild.id, includingDeleted: false)) ?? []
        }

        var suggestions: [(label: String, date: Date)] = []
        let timeFormatter = Date.FormatStyle(date: .omitted, time: .shortened)

        if case let .bottleFeed(feed) = timeline.first(where: { if case .bottleFeed = $0 { true } else { false } }) {
            suggestions.append((label: "Last bottle at \(feed.metadata.occurredAt.formatted(timeFormatter))", date: feed.metadata.occurredAt))
        }

        if case let .breastFeed(feed) = timeline.first(where: { if case .breastFeed = $0 { true } else { false } }) {
            suggestions.append((label: "Last feed at \(feed.metadata.occurredAt.formatted(timeFormatter))", date: feed.metadata.occurredAt))
        }

        if case let .nappy(nappy) = timeline.first(where: { if case .nappy = $0 { true } else { false } }) {
            suggestions.append((label: "Last nappy at \(nappy.metadata.occurredAt.formatted(timeFormatter))", date: nappy.metadata.occurredAt))
        }

        return suggestions
    }

    public func smartBottleAmounts() -> [Int] {
        guard let currentChild else { return [] }
        return PerformanceLog.measure("Bottle amount suggestions") {
            (try? FetchSmartBottleAmountsUseCase(eventRepository: eventRepository)
                .execute(.init(childID: currentChild.id, referenceTime: Date()))) ?? []
        }
    }

    /// Medicine names previously logged for the current child, most-recent first.
    public func recentMedicineNames() -> [String] {
        guard let currentChild else { return [] }
        return PerformanceLog.measure("Recent medicine names") {
            (try? FetchRecentMedicineNamesUseCase(eventRepository: eventRepository)
                .execute(.init(childID: currentChild.id))) ?? []
        }
    }

    /// Every distinct food name previously logged for the current child, most-recent first.
    /// The food editor filters and caps these for its suggestion chips and lists them all in "View all foods".
    public func recentFoodNames() -> [String] {
        guard let currentChild else { return [] }
        return PerformanceLog.measure("Recent food names") {
            (try? FetchRecentFoodNamesUseCase(eventRepository: eventRepository)
                .execute(.init(childID: currentChild.id, limit: nil))) ?? []
        }
    }

    @discardableResult
    public func saveFoodPreset(
        foodName: String,
        amount: Double,
        unit: FoodUnit,
        customUnitLabel: String?
    ) -> Bool {
        perform(reloadingEvents: false) {
            guard let currentChild, let currentMembership, let localUser else {
                throw ChildProfileValidationError.insufficientPermissions
            }
            _ = try SaveFoodPresetUseCase(repository: foodPresetRepository).execute(.init(
                childID: currentChild.id,
                localUserID: localUser.id,
                foodName: foodName,
                amount: amount,
                unit: unit,
                customUnitLabel: customUnitLabel,
                membership: currentMembership
            ))
        }
    }

    @discardableResult
    public func updateFoodPreset(
        id: UUID,
        foodName: String,
        amount: Double,
        unit: FoodUnit,
        customUnitLabel: String?
    ) -> Bool {
        perform(reloadingEvents: false) {
            guard let currentMembership, let localUser else {
                throw ChildProfileValidationError.insufficientPermissions
            }
            try UpdateFoodPresetUseCase(repository: foodPresetRepository).execute(.init(
                presetID: id,
                localUserID: localUser.id,
                foodName: foodName,
                amount: amount,
                unit: unit,
                customUnitLabel: customUnitLabel,
                membership: currentMembership
            ))
        }
    }

    @discardableResult
    public func deleteFoodPreset(id: UUID) -> Bool {
        perform(reloadingEvents: false) {
            guard let currentMembership, let localUser else {
                throw ChildProfileValidationError.insufficientPermissions
            }
            try DeleteFoodPresetUseCase(repository: foodPresetRepository).execute(.init(
                presetID: id,
                localUserID: localUser.id,
                membership: currentMembership
            ))
        }
    }

    @discardableResult
    public func reorderFoodPresets(ids: [UUID]) -> Bool {
        perform(reloadingEvents: false) {
            guard let currentMembership, let localUser else {
                throw ChildProfileValidationError.insufficientPermissions
            }
            try ReorderFoodPresetsUseCase(repository: foodPresetRepository).execute(.init(
                orderedPresetIDs: ids,
                localUserID: localUser.id,
                membership: currentMembership
            ))
        }
    }

    /// Default ml quick-pick amounts for the current child, chosen by age.
    public func medicationMillilitreAmounts() -> [Double] {
        MedicationCatalog.defaultMillilitreAmounts(forBirthDate: currentChild?.birthDate)
    }

    public func updateBottleQuickAmounts(_ amounts: [Int]?) {
        perform(reloadingEvents: false) {
            guard let currentChild else { return }
            _ = try SaveBottleQuickAmountsUseCase(childRepository: childRepository)
                .execute(.init(child: currentChild, amounts: amounts))
        }
    }

    @discardableResult
    public func updateSleep(
        id: UUID,
        startedAt: Date,
        endedAt: Date
    ) -> Bool {
        performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            try UpdateSleepUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    startedAt: startedAt,
                    endedAt: endedAt,
                    membership: currentMembership
                ))
            return id
        }
    }

    @discardableResult
    public func resumeSleep(id: UUID, startedAt: Date) -> Bool {
        let succeeded = performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            _ = try ResumeSleepUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    startedAt: startedAt,
                    membership: currentMembership
                ))
            return id
        }
        if succeeded {
            cancelSleepDriftNotification()
            scheduleSleepDriftNotificationIfNeeded()
        }
        return succeeded
    }

    @discardableResult
    public func deleteEvent(id: UUID) -> Bool {
        guard let childID = currentChild?.id else { return false }
        let succeeded = performEventChange {
            guard let currentMembership else { throw ChildProfileValidationError.insufficientPermissions }
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            clearUndoDeleteState()
            if let event = try DeleteEventUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(
                    eventID: id,
                    localUserID: localUser.id,
                    membership: currentMembership
                )) {
                pendingUndoDeletedEvent = event
                undoDeleteMessage = "\(eventTitle(for: event)) deleted"
                startUndoDeleteExpiryTask()
                if case let .medication(medication) = event {
                    Task { @MainActor in
                        await CancelMedicationReminderUseCase.execute(
                            childID: childID,
                            medicineName: medication.medicineName,
                            notificationManager: localNotificationManager
                        )
                        await refreshPendingMedicationReminders()
                    }
                }
            }
            return id
        }
        return succeeded
    }

    public func undoLastDeletedEvent() {
        performEventChange {
            guard let localUser else { throw ChildProfileValidationError.insufficientPermissions }
            guard let pendingUndoDeletedEvent else { return nil }
            let event = try RestoreDeletedEventUseCase(
                eventRepository: eventRepository,
                hapticFeedbackProvider: hapticFeedbackProvider
            )
                .execute(.init(event: pendingUndoDeletedEvent, restoredBy: localUser.id))
            clearUndoDeleteState()
            return event.id
        }
    }

    /// - Parameter reloadingEvents: Pass `false` when the operation can't affect
    ///   any events.
    @discardableResult
    private func perform(reloadingEvents: Bool = true, _ operation: () throws -> Void) -> Bool {
        do {
            try operation()
            refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: reloadingEvents)
            syncAfterLocalWrite()
            return true
        } catch {
            handleFailedOperation(error)
            return false
        }
    }

    /// Runs an operation that changes at most one event, and returns its ID.
    /// Only that event is read back, rather than the whole history.
    @discardableResult
    private func performEventChange(
        onSuccess: (() -> Void)? = nil,
        _ operation: () throws -> UUID?
    ) -> Bool {
        saveStallMonitor.start("a save")
        defer { saveStallMonitor.finish(after: .seconds(1)) }

        do {
            try PerformanceLog.measure("Save event") {
                if let eventID = try operation() {
                    updateEventHistory(withEventID: eventID)
                }
            }
            onSuccess?()
            refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: false)
            syncAfterLocalWrite()
            return true
        } catch {
            handleFailedOperation(error)
            return false
        }
    }

    private func syncAfterLocalWrite() {
        Task { @MainActor in
            await runSyncRefresh { await self.syncEngine.refreshAfterLocalWrite() }
        }
    }

    private func handleFailedOperation(_ error: Error) {
        AppLogger.shared.log(.error, category: "AppModel", "perform failed: \(error)")
        setErrorMessage(resolveErrorMessage(for: error), haptic: .actionFailed)
        refresh(selecting: childSelectionStore.loadSelectedChildID())
    }

    private func updateEventHistory(withEventID id: UUID) {
        guard let event = try? eventRepository.loadEvent(id: id) else {
            // Dropping the history makes the next refresh reload it.
            eventHistory = nil
            return
        }

        eventHistory?.apply(event)
    }

    private func handleSuccessfulEventLog() {
        let shouldRequestReview = HandleLoggedEventForAppReviewUseCase(
            stateStore: appReviewPromptStateStore
        )
        .execute(.init(minimumLoggedEventsBeforePrompt: 5))

        if shouldRequestReview {
            appReviewRequester.requestReview()
        }

        scheduleInactivityDriftNotificationIfNeeded()
    }

    private func scheduleSleepDriftNotificationIfNeeded() {
        Task { @MainActor in
            await scheduleSleepDriftNotificationIfNeededAsync()
        }
    }

    private func scheduleSleepDriftNotificationIfNeededAsync() async {
        guard isReminderNotificationsEnabled else { return }
        guard let child = currentChild, let activeSleep else { return }
        let completedSleeps = events
            .compactMap { event -> SleepEvent? in
                guard case let .sleep(s) = event, s.endedAt != nil else { return nil }
                return s
            }
            .sorted { ($0.endedAt ?? $0.startedAt) > ($1.endedAt ?? $1.startedAt) }
        await ScheduleSleepDriftNotificationUseCase.execute(
            input: .init(
                childID: child.id,
                childName: child.name,
                activeSleepStartedAt: activeSleep.startedAt,
                completedSleepEvents: completedSleeps
            ),
            notificationManager: localNotificationManager
        )
    }

    private func scheduleInactivityDriftNotificationIfNeeded() {
        Task { @MainActor in
            await scheduleInactivityDriftNotificationIfNeededAsync()
        }
    }

    private func scheduleInactivityDriftNotificationIfNeededAsync() async {
        guard isReminderNotificationsEnabled else { return }
        guard let child = currentChild else { return }
        guard let lastEvent = events.max(by: { $0.metadata.occurredAt < $1.metadata.occurredAt }) else { return }
        await ScheduleInactivityDriftNotificationUseCase.execute(
            input: .init(
                childID: child.id,
                childName: child.name,
                lastEventOccurredAt: lastEvent.metadata.occurredAt,
                allEvents: events
            ),
            notificationManager: localNotificationManager
        )
    }

    private func cancelSleepDriftNotification() {
        Task { @MainActor in
            await cancelSleepDriftNotificationAsync()
        }
    }

    private func cancelSleepDriftNotificationAsync() async {
        guard let child = currentChild else { return }
        await localNotificationManager.cancelSleepDriftNotification(childID: child.id)
    }

    private func cancelInactivityDriftNotification() {
        Task { @MainActor in
            await cancelInactivityDriftNotificationAsync()
        }
    }

    private func cancelInactivityDriftNotificationAsync() async {
        guard let child = currentChild else { return }
        await localNotificationManager.cancelInactivityDriftNotification(childID: child.id)
    }

    private func cancelAllDriftNotifications() {
        cancelSleepDriftNotification()
        cancelInactivityDriftNotification()
    }

    private func cancelAllDriftNotificationsAsync() async {
        await cancelSleepDriftNotificationAsync()
        await cancelInactivityDriftNotificationAsync()
    }

    private func rescheduleAllDriftNotifications() {
        Task { @MainActor in
            await rescheduleAllDriftNotificationsAsync()
        }
    }

    private func rescheduleAllDriftNotificationsAsync() async {
        guard isReminderNotificationsEnabled else {
            await cancelAllDriftNotificationsAsync()
            return
        }
        if activeSleep != nil {
            await scheduleSleepDriftNotificationIfNeededAsync()
        }
        await scheduleInactivityDriftNotificationIfNeededAsync()
    }

    /// - Parameter reloadingEvents: Pass `false` when only `eventHistory` or the
    ///   way it is shown has changed. Synced changes are picked up either way.
    private func refresh(selecting selectedChildID: UUID?, reloadingEvents: Bool = true) {
        var timer = StepTimer()
        defer { PerformanceLog.record("Refresh screens: \(timer.summary), \(events.count) events") }

        do {
            localUser = try userIdentityRepository.loadLocalUser()

            guard let localUser else {
                route = .identityOnboarding
                if !isInteractiveOnboardingActive {
                    isInteractiveOnboardingActive = true
                }
                activeChildren = []
                archivedChildren = []
                clearProfileData()
                stopLiveActivity()
                return
            }

            activeChildren = try loadChildSummaries(
                children: childRepository.loadActiveChildren(for: localUser.id),
                userID: localUser.id
            )
            archivedChildren = try loadChildSummaries(
                children: childRepository.loadArchivedChildren(for: localUser.id),
                userID: localUser.id
            )
            logger.info("refresh — localUserID: \(localUser.id, privacy: .public), active: \(self.activeChildren.count, privacy: .public), archived: \(self.archivedChildren.count, privacy: .public)")
            AppLogger.shared.log(.info, category: "AppModel", "refresh — active: \(self.activeChildren.count), archived: \(self.archivedChildren.count)")

            guard !activeChildren.isEmpty else {
                route = .noChildren
                clearProfileData()
                stopLiveActivity()
                return
            }

            let effectiveSelectedChildID = selectedChildID ?? childSelectionStore.loadSelectedChildID()
            let selectedSummary = activeChildren.first(where: { summary in
                summary.child.id == effectiveSelectedChildID
            })

            if activeChildren.count > 1 && selectedSummary == nil {
                route = .childPicker
                clearProfileData()
                stopLiveActivity()
                return
            }

            let currentSummary = selectedSummary ?? activeChildren[0]
            childSelectionStore.saveSelectedChildID(currentSummary.child.id)
            synchronizeTimelineSelection(for: currentSummary.child.id)

            let visibleEvents = try timer.measure("history") {
                try loadVisibleEvents(
                    for: currentSummary.child.id,
                    reloading: reloadingEvents
                )
            }
            let loadedFoodPresets = try foodPresetRepository.loadPresets(
                for: currentSummary.child.id,
                includingDeleted: false
            )
            let builtTimelinePages = timer.measure("day pages") {
                loadTimelinePages(
                    child: currentSummary.child,
                    from: visibleEvents,
                    days: timelineVisibleDays(for: timelineSelectedDay)
                )
            }
            let currentActiveSleep = try eventRepository.loadActiveSleepEvent(for: currentSummary.child.id)
            let childMemberships = try membershipRepository.loadMemberships(for: currentSummary.child.id)
            let userIDs = childMemberships.map(\.userID)
            let users = try userIdentityRepository.loadUsers(for: userIDs)

            guard let resolvedMembership = childMemberships.first(where: { m in
                m.userID == localUser.id && m.status == .active
            }) else {
                throw ChildProfileValidationError.invalidMembershipTransition(from: .removed, to: .active)
            }

            let status = CloudKitStatusViewState(summary: syncEngine.statusSummary)
            let pendingCounts = timer.measure("pending changes") {
                (try? syncEngine.loadPendingChangeCounts()) ?? [:]
            }
            let builtPendingChanges: [PendingChangeSummaryItem] = [
                (.bathEvent,        "drop.fill",                   "Baths"),
                (.breastFeedEvent, "figure.seated.side.air.upper", "Breast feeds"),
                (.bottleFeedEvent, "waterbottle.fill",             "Bottle feeds"),
                (.foodEvent,       "fork.knife",                   "Food entries"),
                (.foodPreset,      "list.star",                    "Food presets"),
                (.sleepEvent,      "moon.zzz.fill",                "Sleep sessions"),
                (.nappyEvent,      "checklist.checked",            "Nappy changes"),
                (.membership,      "person.2.fill",                "Sharing info"),
                (.child,           "person.fill",                  "Profile data"),
            ].compactMap { (type, icon, label) in
                guard let count = pendingCounts[type], count > 0 else { return nil }
                return PendingChangeSummaryItem(icon: icon, label: label, count: count)
            }
            let builtPendingInvites = syncEngine.pendingInvites(for: currentSummary.child.id).map { invite in
                PendingShareInviteViewState(
                    id: invite.id,
                    displayName: invite.displayName,
                    statusLabel: invite.acceptanceStatus == .pending ? "Pending invitation" : "Invited"
                )
            }
            let builtStripColumns = timer.measure("week strip") {
                buildTimelineStripColumns(
                    from: buildTimelineStripDatasetUseCase.execute(
                        events: visibleEvents,
                        calendar: calendar
                    )
                )
            }

            // Set flat observable properties — triggers ViewModel recomputation
            events = visibleEvents
            foodPresets = loadedFoodPresets
            currentChild = currentSummary.child
            currentMembership = resolvedMembership
            activeSleep = currentActiveSleep
            timelinePages = builtTimelinePages
            timelineStripColumns = builtStripColumns
            cloudKitStatus = status
            memberships = childMemberships
            membershipUsers = users
            pendingChanges = builtPendingChanges
            pendingShareInvites = builtPendingInvites

            route = .childProfile
            // ActivityKit only permits *starting* a Live Activity while the app is in
            // the foreground, so reconcile on every successful foreground refresh. The
            // manager dedups against the activity's actual content and renews the
            // system's ~8h update budget here, so repeated calls are cheap and required.
            synchronizeFeedLiveActivity()
        } catch {
            AppLogger.shared.log(.error, category: "AppModel", "refresh failed: \(error)")
            setErrorMessage(resolveErrorMessage(for: error))
            // Only redirect to identity onboarding when there is genuinely no
            // local user. Data errors (e.g. owner membership not yet synced on a
            // shared child) must not wipe out the user's session.
            if localUser == nil {
                route = .identityOnboarding
                stopLiveActivity()
            }
        }
    }

    private func stopLiveActivity() {
        liveActivityManager.synchronize(with: nil)
    }

    private func synchronizeFeedLiveActivity() {
        SyncFeedLiveActivityUseCase.execute(
            events: events,
            child: currentChild,
            activeSleep: activeSleep,
            isLiveActivityEnabled: isLiveActivityEnabled,
            liveActivityManager: liveActivityManager
        )
    }

    private func clearProfileData() {
        eventHistory = nil
        events = []
        foodPresets = []
        currentChild = nil
        currentMembership = nil
        activeSleep = nil
        timelinePages = []
        timelineStripColumns = []
        memberships = []
        membershipUsers = []
        pendingChanges = []
        pendingShareInvites = []
        timelineChildID = nil
    }

    private func loadChildSummaries(
        children: [Child],
        userID: UUID
    ) throws -> [ChildSummary] {
        var summaries: [ChildSummary] = []

        for child in children {
            let memberships = try membershipRepository.loadMemberships(for: child.id)
            guard let membership = memberships.first(where: { membership in
                membership.userID == userID && membership.status == .active
            }) else {
                let statuses = memberships
                    .filter { $0.userID == userID }
                    .map { "\($0.status)" }
                    .joined(separator: ", ")
                let allRoles = memberships
                    .map { "userID=\($0.userID == userID ? "self" : "other") role=\($0.role) status=\($0.status)" }
                    .joined(separator: "; ")
                logger.warning(
                    "loadChildSummaries — skipping child '\(child.name, privacy: .private)': no active membership for local user. Self statuses: [\(statuses, privacy: .public)]. All memberships: [\(allRoles, privacy: .public)]"
                )
                AppLogger.shared.log(.warning, category: "AppModel", "loadChildSummaries — skipping child: no active membership for local user. Self statuses: [\(statuses)]. All memberships: [\(allRoles)]")
                continue
            }

            summaries.append(ChildSummary(child: child, membership: membership))
        }

        return summaries.sorted { left, right in
            left.child.createdAt < right.child.createdAt
        }
    }

    private func loadVisibleEvents(for childID: UUID, reloading: Bool) throws -> [BabyEvent] {
        try loadEventHistory(for: childID, reloading: reloading)
            .events
            .filter { enabledEventKinds.contains($0.kind) }
    }

    private func loadEventHistory(for childID: UUID, reloading: Bool) throws -> LoadedEventHistory {
        if !reloading,
           let eventHistory,
           eventHistory.childID == childID,
           eventHistory.remoteChangeCount == syncEngine.remoteEventChangeCount {
            return eventHistory
        }

        let history = LoadedEventHistory(
            childID: childID,
            remoteChangeCount: syncEngine.remoteEventChangeCount,
            events: try eventRepository.loadTimeline(for: childID, includingDeleted: false)
        )
        eventHistory = history
        return history
    }

    private func loadTimelinePages(
        child: Child,
        from events: [BabyEvent],
        days: [Date]
    ) -> [TimelineDayGridPageState] {
        days.map { day in
            let dayStart = calendar.startOfDay(for: day)
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            let dayEvents = events.filter { $0.overlaps(startOfDay: dayStart, endOfDay: dayEnd) }
            let gridDataset = buildTimelineDayGridDatasetUseCase.execute(
                events: dayEvents,
                day: dayStart,
                calendar: calendar
            )
            let grid = buildTimelineDayGridViewState(
                from: gridDataset,
                events: dayEvents,
                child: child,
                day: dayStart
            )

            return TimelineDayGridPageState(
                date: dayStart,
                dayTitle: timelineDayTitle(for: dayStart),
                shortWeekdayTitle: dayStart.formatted(.dateTime.weekday(.abbreviated)),
                isToday: calendar.isDateInToday(dayStart),
                grid: grid,
                emptyStateTitle: "No events for this day",
                emptyStateMessage: "Try another day or use Quick Log to add the next event."
            )
        }
    }

    private func buildTimelineDayGridViewState(
        from dataset: TimelineDayGridDataset,
        events: [BabyEvent],
        child: Child,
        day: Date
    ) -> TimelineDayGridViewState? {
        let eventsByID = Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0) })

        let columns = dataset.columns
            .filter { enabledEventKinds.contains(eventKind(for: $0.kind)) }
            .map { column in
                TimelineDayGridColumnViewState(
                    kind: column.kind,
                    title: timelineColumnTitle(for: column.kind),
                    items: column.placements.compactMap { placement in
                        let groupedEvents = placement.eventIDs.compactMap { eventsByID[$0] }
                        guard !groupedEvents.isEmpty else {
                            return nil
                        }

                        return makeTimelineDayGridItem(
                            placement: placement,
                            events: groupedEvents,
                            child: child,
                            day: day,
                            slotMinutes: dataset.slotMinutes
                        )
                    }
                )
            }

        let hasItems = columns.contains { !$0.items.isEmpty }
        guard hasItems else {
            return nil
        }

        return TimelineDayGridViewState(
            slotMinutes: dataset.slotMinutes,
            columns: columns
        )
    }

    private func makeTimelineDayGridItem(
        placement: TimelineDayGridPlacement,
        events: [BabyEvent],
        child: Child,
        day: Date,
        slotMinutes: Int
    ) -> TimelineDayGridItemViewState {
        if let event = events.first, events.count == 1 {
            let actionPayload = eventActionPayload(for: event)
            let lines = timelineDayGridLines(
                for: event,
                preferredFeedVolumeUnit: child.preferredFeedVolumeUnit
            )
            return TimelineDayGridItemViewState(
                id: event.id.uuidString,
                columnKind: placement.columnKind,
                startSlotIndex: placement.startSlotIndex,
                endSlotIndex: placement.endSlotIndex,
                eventIDs: placement.eventIDs,
                count: 1,
                title: lines.title,
                detailText: lines.detailText,
                timeText: lines.timeText,
                actionPayloads: [actionPayload]
            )
        }

        let actionPayloads = events.map(eventActionPayload(for:))
        return TimelineDayGridItemViewState(
            id: placement.eventIDs.map(\.uuidString).joined(separator: "-"),
            columnKind: placement.columnKind,
            startSlotIndex: placement.startSlotIndex,
            endSlotIndex: placement.endSlotIndex,
            eventIDs: placement.eventIDs,
            count: events.count,
            title: "\(events.count) events",
            detailText: groupedTimelineDetailText(for: events),
            timeText: groupedTimelineTimeText(
                day: day,
                startSlotIndex: placement.startSlotIndex,
                endSlotIndex: placement.endSlotIndex,
                slotMinutes: slotMinutes
            ),
            actionPayloads: actionPayloads,
            groupedEntries: events.compactMap {
                EventCardViewState(
                    event: $0,
                    preferredFeedVolumeUnit: child.preferredFeedVolumeUnit,
                    timestampText: timelineTimeText(for: $0)
                )
            }
        )
    }

    private func groupedTimelineDetailText(for events: [BabyEvent]) -> String {
        let uniqueTitles = Array(Set(events.map(BabyEventPresentation.title(for:)))).sorted()
        if uniqueTitles.count > 1 {
            return uniqueTitles.prefix(2).joined(separator: ", ")
        }

        return "Multiple events"
    }

    private func groupedTimelineTimeText(
        day: Date,
        startSlotIndex: Int,
        endSlotIndex: Int,
        slotMinutes: Int
    ) -> String {
        let start = calendar.date(
            byAdding: .minute,
            value: startSlotIndex * slotMinutes,
            to: day
        ) ?? day
        let end = calendar.date(
            byAdding: .minute,
            value: endSlotIndex * slotMinutes,
            to: day
        ) ?? day
        return "\(shortTimeText(for: start))-\(shortTimeText(for: end))"
    }

    private func timelineColumnTitle(for kind: TimelineDayGridColumnKind) -> String {
        switch kind {
        case .sleep:
            return "Sleep"
        case .nappy:
            return "Nappy"
        case .bath:
            return "Bath"
        case .bottleFeed:
            return "Bottle"
        case .food:
            return "Food"
        case .breastFeed:
            return "Breast"
        case .medication:
            return "Medication"
        }
    }

    private func eventKind(for columnKind: TimelineDayGridColumnKind) -> BabyEventKind {
        switch columnKind {
        case .sleep: return .sleep
        case .nappy: return .nappy
        case .bath: return .bath
        case .bottleFeed: return .bottleFeed
        case .food: return .food
        case .breastFeed: return .breastFeed
        case .medication: return .medication
        }
    }

    private func timelineTimeText(for event: BabyEvent) -> String {
        switch event {
        case let .bath(bath):
            return shortTimeText(for: bath.metadata.occurredAt)
        case let .breastFeed(feed):
            return "\(shortTimeText(for: feed.startedAt))-\(shortTimeText(for: feed.endedAt))"
        case let .bottleFeed(feed):
            return shortTimeText(for: feed.metadata.occurredAt)
        case let .food(food):
            return shortTimeText(for: food.metadata.occurredAt)
        case let .sleep(sleep):
            if let endedAt = sleep.endedAt {
                return "\(shortTimeText(for: sleep.startedAt))-\(shortTimeText(for: endedAt))"
            }
            return "Started \(shortTimeText(for: sleep.startedAt))"
        case let .nappy(nappy):
            return shortTimeText(for: nappy.metadata.occurredAt)
        case let .medication(medication):
            return shortTimeText(for: medication.metadata.occurredAt)
        }
    }

    private func timelineDayGridLines(
        for event: BabyEvent,
        preferredFeedVolumeUnit: FeedVolumeUnit
    ) -> (
        title: String,
        detailText: String,
        timeText: String
    ) {
        switch event {
        case let .sleep(sleep):
            return (
                title: sleepDurationText(for: sleep),
                detailText: shortTimeText(for: sleep.startedAt),
                timeText: sleep.endedAt.map(shortTimeText(for:)) ?? ""
            )
        case let .nappy(nappy):
            return (
                title: timelineNappyTypeText(for: nappy.type),
                detailText: "",
                timeText: ""
            )
        case let .bath(bath):
            return (
                title: "Bath",
                detailText: BabyEventPresentation.detailText(for: .bath(bath)) ?? "",
                timeText: ""
            )
        case let .bottleFeed(feed):
            return (
                title: FeedVolumePresentation.amountText(
                    for: feed.amountMilliliters,
                    unit: preferredFeedVolumeUnit
                ),
                detailText: "",
                timeText: ""
            )
        case let .food(food):
            return (title: food.foodName, detailText: food.displayAmount, timeText: "")
        case let .breastFeed(feed):
            let durationMinutes = max(1, Int(feed.endedAt.timeIntervalSince(feed.startedAt) / 60))
            return (
                title: DurationText.short(minutes: durationMinutes, minuteStyle: .word),
                detailText: "",
                timeText: ""
            )
        case let .medication(medication):
            return (
                title: medication.medicineName,
                detailText: "\(medication.formattedAmount) \(medication.displayUnit)",
                timeText: ""
            )
        }
    }

    private func sleepDurationText(for sleep: SleepEvent) -> String {
        let end = sleep.endedAt ?? .now
        let durationMinutes = max(1, Int(end.timeIntervalSince(sleep.startedAt) / 60))
        return DurationText.short(minutes: durationMinutes)
    }

    private func timelineNappyTypeText(for type: NappyType) -> String {
        switch type {
        case .dry:
            "Dry"
        case .wee:
            "Pee"
        case .poo:
            "Poo"
        case .mixed:
            "Mixed"
        }
    }

    private func eventActionPayload(for event: BabyEvent) -> EventActionPayload {
        switch event {
        case let .bath(bath):
            return .editBath(
                occurredAt: bath.metadata.occurredAt,
                usedShampoo: bath.usedShampoo,
                usedSoap: bath.usedSoap
            )
        case let .breastFeed(feed):
            let durationMinutes = max(1, Int(feed.endedAt.timeIntervalSince(feed.startedAt) / 60))
            return .editBreastFeed(
                durationMinutes: durationMinutes,
                endTime: feed.endedAt,
                side: feed.side,
                leftDurationSeconds: feed.leftDurationSeconds,
                rightDurationSeconds: feed.rightDurationSeconds
            )
        case let .bottleFeed(feed):
            return .editBottleFeed(
                amountMilliliters: feed.amountMilliliters,
                occurredAt: feed.metadata.occurredAt,
                milkType: feed.milkType
            )
        case let .food(food):
            return .editFood(
                occurredAt: food.metadata.occurredAt,
                foodName: food.foodName,
                amount: food.amount,
                unit: food.unit,
                customUnitLabel: food.customUnitLabel
            )
        case let .sleep(sleep):
            if let endedAt = sleep.endedAt {
                return .editSleep(startedAt: sleep.startedAt, endedAt: endedAt)
            }
            return .endSleep(startedAt: sleep.startedAt)
        case let .nappy(nappy):
            return .editNappy(
                type: nappy.type,
                occurredAt: nappy.metadata.occurredAt,
                peeVolume: nappy.peeVolume,
                pooVolume: nappy.pooVolume,
                pooColor: nappy.pooColor
            )
        case let .medication(medication):
            return .editMedication(
                occurredAt: medication.metadata.occurredAt,
                medicineName: medication.medicineName,
                amount: medication.amount,
                unit: medication.unit,
                customUnitLabel: medication.customUnitLabel
            )
        }
    }

    private func shortTimeText(for date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private func eventTitle(for event: BabyEvent) -> String {
        BabyEventPresentation.title(for: event)
    }

    /// Cancels all in-flight background timer tasks (undo delete, sync indicator, transient message).
    /// Call this in test teardown to prevent leaked tasks from blocking the main actor between tests.
    public func cancelPendingTasks() {
        undoDeleteTask?.cancel()
        undoDeleteTask = nil
        syncIndicatorDismissTask?.cancel()
        syncIndicatorDismissTask = nil
        transientMessageDismissTask?.cancel()
        transientMessageDismissTask = nil
        saveStallMonitor.stop()
        syncStallMonitor.stop()
    }

    private func startUndoDeleteExpiryTask() {
        undoDeleteTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(10))

            guard !Task.isCancelled else {
                return
            }

            clearUndoDeleteState()
        }
    }

    private func clearUndoDeleteState() {
        undoDeleteTask?.cancel()
        undoDeleteTask = nil
        pendingUndoDeletedEvent = nil
        undoDeleteMessage = nil
    }

    private func nextSelectedChildID(afterDeleting deletedChildID: UUID) throws -> UUID? {
        guard let localUser else {
            return nil
        }

        return try childRepository
            .loadActiveChildren(for: localUser.id)
            .first(where: { $0.id != deletedChildID })?
            .id
    }

    private func resolveErrorMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }

        return "Something went wrong. Please try again."
    }

    private func normalizedTimelineDay(for date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    private func synchronizeTimelineSelection(for childID: UUID) {
        guard timelineChildID != childID else {
            return
        }

        timelineChildID = childID
        timelineSelectedDay = normalizedTimelineDay(for: .now)
        timelineDisplayMode = .day
        activeEventFilter = .empty
    }

    private func buildTimelineStripColumns(
        from dataset: TimelineStripDataset
    ) -> [TimelineStripDayColumnViewState] {
        dataset.columns.map { column in
            TimelineStripDayColumnViewState(
                date: column.date,
                shortWeekdayTitle: column.date.formatted(.dateTime.weekday(.abbreviated)),
                dayNumberTitle: column.date.formatted(.dateTime.day()),
                isToday: calendar.isDateInToday(column.date),
                slots: column.slots.map(\.kind)
            )
        }
    }

    private func timelineDayTitle(for day: Date) -> String {
        if calendar.isDateInToday(day) {
            return "Today"
        }

        if calendar.isDateInYesterday(day) {
            return "Yesterday"
        }

        return day.formatted(date: .numeric, time: .omitted)
    }

    private func timelineVisibleDays(for selectedDay: Date) -> [Date] {
        let normalizedDay = normalizedTimelineDay(for: selectedDay)
        var mondayCalendar = calendar
        mondayCalendar.firstWeekday = 2

        let components = mondayCalendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: normalizedDay)
        guard let weekStart = mondayCalendar.date(from: components) else {
            return [normalizedDay]
        }

        return (0..<7).compactMap { offset in
            mondayCalendar.date(byAdding: .day, value: offset, to: weekStart).map(normalizedTimelineDay(for:))
        }
    }


    // MARK: - CSV Import

    public func parseCSVForImport(data: Data) {
        guard let currentChild else {
            setCSVImportError("No active child selected")
            return
        }

        let parseResult = HuckleberryCSVParser().parse(data: data)

        do {
            let taggedEvents = try CheckImportDuplicatesUseCase(eventRepository: eventRepository)
                .execute(.init(events: parseResult.events, childID: currentChild.id))
            csvImportState = .previewing(ImportPreviewState(parseResult: parseResult, taggedEvents: taggedEvents))
        } catch {
            // If duplicate check fails, treat everything as new
            let taggedEvents = parseResult.events.map { TaggedImportEvent(event: $0, duplicateStatus: .new) }
            csvImportState = .previewing(ImportPreviewState(parseResult: parseResult, taggedEvents: taggedEvents))
        }
    }

    public func reportImportFileError(_ message: String) {
        setCSVImportError(message)
    }

    public func toggleImportEvent(id: UUID) {
        guard case .previewing(var previewState) = csvImportState else { return }
        previewState.toggle(id)
        csvImportState = .previewing(previewState)
    }

    public func skipAllDuplicates() {
        guard case .previewing(var previewState) = csvImportState else { return }
        previewState.skipAllDuplicates()
        csvImportState = .previewing(previewState)
    }

    public func selectAllImportEvents() {
        guard case .previewing(var previewState) = csvImportState else { return }
        previewState.selectAllEvents()
        csvImportState = .previewing(previewState)
    }

    public func confirmImport() {
        guard case .previewing(let previewState) = csvImportState else { return }
        guard let currentChild, let currentMembership, let localUser else {
            setCSVImportError("No active child selected")
            return
        }

        let eventsToImport = previewState.selectedEvents
        guard !eventsToImport.isEmpty else {
            setCSVImportError("No events selected to import")
            return
        }

        let importTotal = eventsToImport.count
        csvImportState = .importing(.init(completed: 0, total: importTotal))

        Task { @MainActor in
            do {
                let saveResult = try await ImportEventsUseCase(
                    eventRepository: eventRepository,
                    hapticFeedbackProvider: hapticFeedbackProvider
                )
                    .execute(
                        .init(
                            events: eventsToImport,
                            childID: currentChild.id,
                            localUserID: localUser.id,
                            membership: currentMembership
                        ),
                        onProgress: { [weak self] completed, total in
                            self?.csvImportState = .importing(.init(completed: completed, total: total))
                        }
                    )
                // Combine parse-level skips with save-level skips in the final result
                let result = CSVImportResult(
                    importedCount: saveResult.importedCount,
                    skippedParseCount: previewState.parseResult.skippedCount,
                    skippedSaveCount: saveResult.skippedSaveCount,
                    skippedReasons: previewState.parseResult.skippedReasons + saveResult.skippedReasons
                )
                csvImportState = .complete(result)
                refresh(selecting: childSelectionStore.loadSelectedChildID())
                await runSyncRefresh { await self.syncEngine.refreshAfterLocalWrite() }
            } catch {
                setCSVImportError(resolveErrorMessage(for: error))
            }
        }
    }

    public func cancelImport() {
        csvImportState = .idle
    }

    public func dismissImportResult() {
        csvImportState = .idle
    }

    // MARK: - Export

    public func exportData() {
        guard let currentChild, let currentMembership else {
            setDataExportError("No active child selected")
            return
        }

        dataExportState = .exporting

        Task { @MainActor in
            do {
                let tempURL = try performExport(child: currentChild, membership: currentMembership)
                dataExportState = .ready(tempURL)
            } catch {
                setDataExportError(resolveErrorMessage(for: error))
            }
        }
    }

    public func dismissExport() {
        dataExportState = .idle
    }

    /// Executes the export and returns the temp-file URL. Used by ``ExportViewModel``.
    public func performExport(child: Child, membership: Membership) throws -> URL {
        let data = try ExportEventsUseCase(
            eventRepository: eventRepository,
            foodPresetRepository: foodPresetRepository,
            hapticFeedbackProvider: hapticFeedbackProvider
        )
        .execute(.init(child: child, membership: membership))

        let childName = child.name
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0 == "-" }
        let dateStamp = Date().formatted(.iso8601.year().month().day())
        let fileName = "Nest-\(childName)-\(dateStamp).json"

        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: tempURL, options: .atomic)
        return tempURL
    }

    // MARK: - Import delegation (used by ImportViewModel)

    /// Tags import candidates as new or duplicate. Used by ``ImportViewModel``.
    public func checkImportDuplicates(events: [ImportableEvent], childID: UUID) throws -> [TaggedImportEvent] {
        try CheckImportDuplicatesUseCase(eventRepository: eventRepository)
            .execute(.init(events: events, childID: childID))
    }

    /// Executes an import batch and triggers a data refresh. Used by ``ImportViewModel``.
    public func performImport(
        events: [ImportableEvent],
        childID: UUID,
        localUserID: UUID,
        membership: Membership,
        onProgress: @escaping @MainActor (Int, Int) -> Void
    ) async throws -> CSVImportResult {
        let result = try await ImportEventsUseCase(
            eventRepository: eventRepository,
            hapticFeedbackProvider: hapticFeedbackProvider
        )
        .execute(
            .init(events: events, childID: childID, localUserID: localUserID, membership: membership),
            onProgress: onProgress
        )
        refresh(selecting: childSelectionStore.loadSelectedChildID())
        await runSyncRefresh { await self.syncEngine.refreshAfterLocalWrite() }
        return result
    }

    /// Creates a new child profile and imports all events from a full Nest backup file.
    /// Both the child and every event receive fresh UUIDs.
    /// Used by the Add Child screen for the "restore from backup" use case.
    public func performImportChildFromNest(
        data: Data,
        onProgress: @escaping @MainActor (Int, Int) -> Void
    ) async throws -> ImportChildWithEventsUseCase.Output {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let exportData = try decoder.decode(NestExportData.self, from: data)

        guard let localUser else {
            throw ChildProfileValidationError.insufficientPermissions
        }

        let output = try await ImportChildWithEventsUseCase(
            childRepository: childRepository,
            membershipRepository: membershipRepository,
            childSelectionStore: childSelectionStore,
            eventRepository: eventRepository,
            foodPresetRepository: foodPresetRepository,
            hapticFeedbackProvider: hapticFeedbackProvider
        ).execute(
            .init(exportData: exportData, localUser: localUser),
            onProgress: onProgress
        )

        refresh(selecting: output.child.id)
        await runSyncRefresh { await self.syncEngine.refreshAfterLocalWrite() }
        return output
    }

    // MARK: - Nest Import

    public func parseNestFileForImport(data: Data) {
        guard let currentChild else {
            setNestImportError("No active child selected")
            return
        }

        let parseResult = NestJSONParser().parse(data: data)

        guard !parseResult.events.isEmpty || parseResult.skippedCount > 0 else {
            setNestImportError("The selected file contains no recognisable events")
            return
        }

        do {
            let taggedEvents = try CheckImportDuplicatesUseCase(eventRepository: eventRepository)
                .execute(.init(events: parseResult.events, childID: currentChild.id))
            nestImportState = .previewing(ImportPreviewState(parseResult: parseResult, taggedEvents: taggedEvents))
        } catch {
            let taggedEvents = parseResult.events.map { TaggedImportEvent(event: $0, duplicateStatus: .new) }
            nestImportState = .previewing(ImportPreviewState(parseResult: parseResult, taggedEvents: taggedEvents))
        }
    }

    public func reportNestImportFileError(_ message: String) {
        setNestImportError(message)
    }

    public func toggleNestImportEvent(id: UUID) {
        guard case .previewing(var previewState) = nestImportState else { return }
        previewState.toggle(id)
        nestImportState = .previewing(previewState)
    }

    public func skipAllNestDuplicates() {
        guard case .previewing(var previewState) = nestImportState else { return }
        previewState.skipAllDuplicates()
        nestImportState = .previewing(previewState)
    }

    public func selectAllNestImportEvents() {
        guard case .previewing(var previewState) = nestImportState else { return }
        previewState.selectAllEvents()
        nestImportState = .previewing(previewState)
    }

    public func confirmNestImport() {
        guard case .previewing(let previewState) = nestImportState else { return }
        guard let currentChild, let currentMembership, let localUser else {
            setNestImportError("No active child selected")
            return
        }

        let eventsToImport = previewState.selectedEvents
        guard !eventsToImport.isEmpty else {
            setNestImportError("No events selected to import")
            return
        }

        let nestImportTotal = eventsToImport.count
        nestImportState = .importing(.init(completed: 0, total: nestImportTotal))

        Task { @MainActor in
            do {
                let saveResult = try await ImportEventsUseCase(
                    eventRepository: eventRepository,
                    hapticFeedbackProvider: hapticFeedbackProvider
                )
                    .execute(
                        .init(
                            events: eventsToImport,
                            childID: currentChild.id,
                            localUserID: localUser.id,
                            membership: currentMembership
                        ),
                        onProgress: { [weak self] completed, total in
                            self?.nestImportState = .importing(.init(completed: completed, total: total))
                        }
                    )
                let result = CSVImportResult(
                    importedCount: saveResult.importedCount,
                    skippedParseCount: previewState.parseResult.skippedCount,
                    skippedSaveCount: saveResult.skippedSaveCount,
                    skippedReasons: previewState.parseResult.skippedReasons + saveResult.skippedReasons
                )
                nestImportState = .complete(result)
                refresh(selecting: childSelectionStore.loadSelectedChildID())
                await runSyncRefresh { await self.syncEngine.refreshAfterLocalWrite() }
            } catch {
                setNestImportError(resolveErrorMessage(for: error))
            }
        }
    }

    public func cancelNestImport() {
        nestImportState = .idle
    }

    public func dismissNestImportResult() {
        nestImportState = .idle
    }

    private func scheduleRemoteSyncNotificationIfNeeded() async {
        let changes = syncEngine.consumeRemoteCaregiverEventChanges()
        let input = BuildRemoteCaregiverNotificationUseCase.Input(changes: changes)
        guard let content = buildRemoteNotificationUseCase.execute(input) else {
            return
        }

        await localNotificationManager.scheduleRemoteSyncNotification(content)
    }

    private func runSyncRefresh(
        reloadingEvents: Bool = false,
        _ operation: @escaping @MainActor () async -> SyncStatusSummary
    ) async {
        syncStallMonitor.start("a sync")
        defer { syncStallMonitor.finish(after: .milliseconds(500)) }

        setSyncIndicator(.syncing)
        historyDownload.syncStarted()
        let summary = await operation()
        refresh(selecting: childSelectionStore.loadSelectedChildID(), reloadingEvents: reloadingEvents)
        finishHistoryDownloadSync(with: summary)
        await rescheduleAllDriftNotificationsAsync()
        updateSyncIndicator(using: summary)
    }

    private func updateSyncIndicator(using summary: SyncStatusSummary) {
        switch summary.state {
        case .upToDate:
            guard summary.lastSyncAt != nil else {
                setSyncIndicator(nil)
                return
            }

            setSyncIndicator(.synced)
            syncIndicatorDismissTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                syncBannerState = nil
            }
        case .failed:
            let cloudKitStatus = CloudKitStatusViewState(summary: summary)
            guard !cloudKitStatus.isAccountUnavailable else {
                setSyncIndicator(nil)
                return
            }

            let message = cloudKitStatus.detailMessage ?? "Sync failed. Local changes are still saved."
            let state: SyncBannerState
            state = .lastSyncFailed(message)
            setSyncIndicator(state)
            playHaptic(.actionFailed)
            syncIndicatorDismissTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                syncBannerState = nil
            }
        default:
            setSyncIndicator(nil)
        }
    }

    private func setSyncIndicator(_ state: SyncBannerState?) {
        syncIndicatorDismissTask?.cancel()
        syncIndicatorDismissTask = nil
        syncBannerState = state
    }

    private func setErrorMessage(
        _ message: String,
        haptic: HapticEvent = .actionFailed
    ) {
        if CloudKitStatusViewState.isAccountUnavailableMessage(message) {
            errorMessage = nil
            return
        }

        errorMessage = message
        playHaptic(haptic)
    }

    private func setCSVImportError(_ message: String) {
        csvImportState = .error(message)
        playHaptic(.actionFailed)
    }

    private func setNestImportError(_ message: String) {
        nestImportState = .error(message)
        playHaptic(.actionFailed)
    }

    private func setDataExportError(_ message: String) {
        dataExportState = .error(message)
        playHaptic(.actionFailed)
    }

    private func showTransientMessage(_ message: String) {
        transientMessageDismissTask?.cancel()
        transientMessage = message
        transientMessageDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))

            guard !Task.isCancelled else {
                return
            }

            transientMessage = nil
        }
    }

    private func resetNavigationStack() {
        navigationResetToken &+= 1
    }

    private func playHaptic(_ event: HapticEvent) {
        hapticFeedbackProvider.play(event)
    }
}

extension AppModel: BackgroundRefreshing {}

// MARK: - In-memory demo factory

public extension AppModel {
    /// Creates a throw-away, fully in-memory model for previewing the interactive
    /// onboarding without touching the user's real stored data.
    ///
    /// SwiftData uses an in-memory store (no disk writes). CloudKit is blocked via
    /// `UnavailableCloudKitClient`. UserDefaults uses a fixed isolated suite that is
    /// wiped before each demo session so no stale entries accumulate on disk.
    @MainActor
    static func makeInMemoryDemoModel() -> AppModel {
        // Use a fixed suite name and clear it before each run so demo sessions
        // never accumulate stale plist entries in the app's Preferences directory.
        let suiteName = "com.adappt.BabyTracker.onboardingPreview"
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        let userDefaults = UserDefaults(suiteName: suiteName) ?? .standard
        let store = try! BabyTrackerModelStore(isStoredInMemoryOnly: true)
        let childRepository = SwiftDataChildRepository(store: store)
        let userIdentityRepository = SwiftDataUserIdentityRepository(store: store, userDefaults: userDefaults)
        let membershipRepository = SwiftDataMembershipRepository(store: store)
        let childSelectionStore = UserDefaultsChildSelectionStore(userDefaults: userDefaults)
        let eventRepository = SwiftDataEventRepository(store: store)
        let syncStateRepository = SwiftDataSyncStateRepository(store: store)
        let recordMetadataRepository = SwiftDataCloudKitRecordMetadataRepository(store: store)
        let syncEngine = CloudKitSyncEngine(
            childRepository: childRepository,
            userIdentityRepository: userIdentityRepository,
            membershipRepository: membershipRepository,
            eventRepository: eventRepository,
            syncStateRepository: syncStateRepository,
            recordMetadataRepository: recordMetadataRepository,
            client: UnavailableCloudKitClient()
        )
        let model = AppModel(
            childRepository: childRepository,
            userIdentityRepository: userIdentityRepository,
            membershipRepository: membershipRepository,
            childSelectionStore: childSelectionStore,
            eventRepository: eventRepository,
            syncEngine: syncEngine,
            liveActivityManager: NoOpFeedLiveActivityManager(),
            liveActivityPreferenceStore: InMemoryLiveActivityPreferenceStore(),
            localNotificationManager: NoOpLocalNotificationManager(),
            hapticFeedbackProvider: NoOpHapticFeedbackProvider()
        )
        // load() triggers refresh() which finds no local user and sets
        // isInteractiveOnboardingActive = true, starting the onboarding flow.
        model.load(performLaunchSync: false)
        return model
    }
}
