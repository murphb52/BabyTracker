import BabyTrackerDomain
import SwiftUI

public struct ChildWorkspaceTabView: View {
    let model: AppModel

    @State private var activeEventSheet: ChildEventSheet?
    @State private var activeGroupedTimelineSheet: TimelineDayGridItemViewState?
    @State private var deleteCandidate: EventDeleteCandidate?
    @State private var showingEditChildSheet = false
    @State private var showingEventFilter = false
    @State private var handledSleepSheetRequestToken = 0
    @State private var summaryViewModel: SummaryViewModel
    @State private var eventHistoryViewModel: EventHistoryViewModel
    @State private var homeViewModel: HomeViewModel
    @State private var timelineViewModel: TimelineViewModel
    @State private var childProfileViewModel: ChildProfileViewModel
    @State private var assistantChatViewModel: AssistantChatViewModel
    @State private var showingAssistant = false
    @State private var quickSwapTip = ChildQuickSwapTip()

    public init(model: AppModel) {
        self.model = model
        _summaryViewModel = State(initialValue: SummaryViewModel(appModel: model))
        _eventHistoryViewModel = State(initialValue: EventHistoryViewModel(appModel: model))
        _homeViewModel = State(initialValue: HomeViewModel(appModel: model))
        _timelineViewModel = State(initialValue: TimelineViewModel(appModel: model))
        _childProfileViewModel = State(initialValue: ChildProfileViewModel(appModel: model))
        _assistantChatViewModel = State(initialValue: AssistantChatViewModel(
            setup: model.assistantSetup,
            makeContext: { model.makeAssistantContext() }
        ))
    }

    public var body: some View {
        @Bindable var bindableModel = model

        TabView(selection: $bindableModel.selectedWorkspaceTab) {
            ChildHomeView(
                model: model,
                viewModel: homeViewModel,
                childProfileViewModel: childProfileViewModel,
                stopSleep: showSleepSheet,
                logPastSleep: { activeEventSheet = .logPastSleep(suggestions: model.sleepStartSuggestions()) },
                quickLogBreastFeed: { activeEventSheet = .quickLogBreastFeed },
                quickLogBottleFeed: { activeEventSheet = .quickLogBottleFeed(smartSuggestions: model.smartBottleAmounts()) },
                quickLogFood: {
                    activeEventSheet = .quickLogFood(
                        recentNames: model.recentFoodNames(),
                        presets: model.foodPresets
                    )
                },
                quickLogSleep: showSleepSheet,
                quickLogNappy: {
                    activeEventSheet = .quickLogNappy(.mixed)
                },
                quickLogBath: { activeEventSheet = .quickLogBath },
                quickLogMedication: {
                    activeEventSheet = .quickLogMedication(
                        recentNames: model.recentMedicineNames(),
                        millilitreAmounts: model.medicationMillilitreAmounts()
                    )
                },
                openProfile: { showingEditChildSheet = true }
            )
            .tag(ChildWorkspaceTab.home)
            .tabItem {
                Label("Home", systemImage: "house")
            }

            EventHistoryView(
                viewModel: eventHistoryViewModel,
                canManageEvents: childProfileViewModel.canManageEvents,
                openEvent: showEventSheet(for:),
                deleteEvent: confirmDelete(for:),
                pendingDeleteEvent: deleteCandidate,
                confirmDelete: performDelete,
                cancelDelete: cancelDelete,
                onRefresh: model.refreshSyncStatus,
                pendingReminderDate: { event in
                    guard case let .editMedication(_, medicineName, _, _, _) = event.actionPayload else { return nil }
                    return model.pendingMedicationReminders.first(where: {
                        $0.childID == model.currentChild?.id &&
                        $0.medicineName.lowercased() == medicineName.lowercased()
                    })?.fireDate
                },
                cancelReminder: { event in
                    guard case let .editMedication(_, medicineName, _, _, _) = event.actionPayload else { return }
                    model.cancelMedicationReminder(medicineName: medicineName)
                }
            )
            .tag(ChildWorkspaceTab.events)
            .tabItem {
                Label("Events", systemImage: "list.bullet.rectangle")
            }

            TimelineScreenView(
                viewModel: timelineViewModel,
                openEvent: showEventSheet(for:),
                deleteEvent: confirmDelete(for:),
                pendingDeleteEvent: deleteCandidate,
                confirmDelete: performDelete,
                cancelDelete: cancelDelete
            )
            .tag(ChildWorkspaceTab.timeline)
            .tabItem {
                Label("Timeline", systemImage: "calendar")
            }

            SummaryScreenView(viewModel: summaryViewModel)
            .tag(ChildWorkspaceTab.summary)
            .tabItem {
                Label("Summary", systemImage: "chart.bar.fill")
            }

            ChildProfileView(
                model: model,
                viewModel: childProfileViewModel,
                editChildAction: { showingEditChildSheet = true },
                shareChildAction: { model.presentShareSheet() },
                archiveAction: { model.archiveCurrentChild() },
                hardDeleteAction: { model.hardDeleteCurrentChild() }
            )
            .tag(ChildWorkspaceTab.profile)
            .tabItem {
                Label("Profile", systemImage: "person.crop.circle")
            }
        }
        .navigationTitle(childProfileViewModel.childName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.selectedWorkspaceTab == .home,
               let currentChild = model.currentChild {
                ToolbarItem(placement: .topBarTrailing) {
                    ChildQuickSwapMenu(
                        currentChild: currentChild,
                        children: model.activeChildren,
                        quickSwapTip: quickSwapTip,
                        viewChild: viewChildProfile(childID:),
                        setActiveChild: model.quickSwitchChild(id:),
                        showNextChild: model.quickSwitchToNextChild
                    )
                }
            }
            if model.selectedWorkspaceTab == .events {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingEventFilter = true
                    } label: {
                        Image(systemName: eventHistoryViewModel.filterIsActive
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle")
                    }
                    .tint(eventHistoryViewModel.filterIsActive ? .accentColor : nil)
                    .accessibilityIdentifier("event-history-filter-button")
                }
            }
            if model.selectedWorkspaceTab == .summary,
               model.assistantSetup.isReadyToAsk {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAssistant = true
                    } label: {
                        Image(systemName: "sparkles")
                    }
                    .accessibilityLabel("Ask Claude")
                    .accessibilityIdentifier("assistant-open-button")
                }
            }
            if model.selectedWorkspaceTab == .timeline {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(timelineViewModel.displayMode == .day ? "Week View" : "Day View") {
                        timelineViewModel.toggleDisplayMode()
                    }
                    .buttonStyle(.automatic)
                    .accessibilityIdentifier("timeline-display-mode-button")
                }
            }
        }
        .sheet(item: $activeEventSheet, onDismiss: {
            activeEventSheet = nil
        }) { sheet in
            eventSheet(for: sheet)
        }
        .sheet(item: $activeGroupedTimelineSheet, onDismiss: {
            activeGroupedTimelineSheet = nil
        }) { item in
            TimelineDayGridGroupedEventsSheetView(
                item: item,
                canManageEvents: childProfileViewModel.canManageEvents,
                openEvent: { entry in
                    activeGroupedTimelineSheet = nil
                    showEventSheet(for: entry)
                }
            )
        }
        .sheet(isPresented: $showingAssistant) {
            AssistantChatView(viewModel: assistantChatViewModel)
        }
        .sheet(isPresented: $showingEventFilter) {
            EventFilterView(
                currentFilter: eventHistoryViewModel.activeFilter,
                enabledEventKinds: model.enabledEventKinds
            ) { newFilter in
                eventHistoryViewModel.updateFilter(newFilter)
            }
        }
        .sheet(isPresented: $showingEditChildSheet) {
            ChildEditSheetView(
                initialName: childProfileViewModel.childName,
                initialBirthDate: childProfileViewModel.child?.birthDate,
                initialImageData: childProfileViewModel.child?.imageData,
                saveAction: { name, birthDate, imageData in
                    model.updateCurrentChild(name: name, birthDate: birthDate, imageData: imageData)
                }
            )
        }
        .sheet(item: $bindableModel.shareSheetState) { shareState in
            CloudKitShareSheetView(
                shareState: shareState,
                childName: childProfileViewModel.childName,
                onSaveFailure: model.handleShareSheetSaveFailure
            )
                .onDisappear {
                    model.dismissShareSheet()
                    model.refreshAfterShareSheet()
                }
        }
        .onAppear {
            processPendingSleepSheetRequest()
        }
        .onChange(of: model.sleepSheetRequestToken) { _, _ in
            processPendingSleepSheetRequest()
        }
    }

    private func processPendingSleepSheetRequest() {
        guard model.sleepSheetRequestToken > handledSleepSheetRequestToken else {
            return
        }

        handledSleepSheetRequestToken = model.sleepSheetRequestToken
        showSleepSheet()
    }

    private func showSleepSheet() {
        if let activeSleepSession = homeViewModel.activeSleepSession {
            activeEventSheet = .endSleep(
                id: activeSleepSession.id,
                startedAt: activeSleepSession.startedAt
            )
        } else {
            activeEventSheet = .startSleep(suggestions: model.sleepStartSuggestions())
        }
    }

    private func viewChildProfile(childID: UUID) {
        if childID == model.currentChild?.id {
            showingEditChildSheet = true
        } else {
            model.selectChild(id: childID)
        }
    }

    private func showEventSheet(for event: EventCardViewState) {
        activeEventSheet = ChildEventSheet(id: event.id, actionPayload: event.actionPayload)
    }

    private func showEventSheet(for event: TimelineDayGridItemViewState) {
        if event.opensGroupedSheet {
            activeGroupedTimelineSheet = event
            return
        }

        guard let eventID = event.primaryEventID,
              let actionPayload = event.primaryActionPayload,
              event.isInteractive else {
            return
        }

        activeEventSheet = ChildEventSheet(id: eventID, actionPayload: actionPayload)
    }

    private func confirmDelete(for event: EventCardViewState) {
        deleteCandidate = EventDeleteCandidate(event: event)
    }

    private func confirmDelete(for event: TimelineDayGridItemViewState) {
        guard event.isInteractive else {
            return
        }

        deleteCandidate = EventDeleteCandidate(event: event)
    }

    private func performDelete() {
        guard let deleteCandidate else {
            return
        }

        _ = model.deleteEvent(id: deleteCandidate.id)
        self.deleteCandidate = nil
    }

    private func cancelDelete() {
        deleteCandidate = nil
    }

    @ViewBuilder
    private func eventSheet(for sheet: ChildEventSheet) -> some View {
        switch sheet {
        case .quickLogBath:
            BathEditorSheetView(
                navigationTitle: "Bath",
                primaryActionTitle: "Save",
                childName: childProfileViewModel.childName,
                initialOccurredAt: Date(),
                initialUsedShampoo: false,
                initialUsedSoap: false
            ) { occurredAt, usedShampoo, usedSoap in
                let didSave = model.logBath(
                    occurredAt: occurredAt,
                    usedShampoo: usedShampoo,
                    usedSoap: usedSoap
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .quickLogMedication(recentNames, millilitreAmounts):
            MedicationEditorSheetView(
                navigationTitle: "Medication",
                primaryActionTitle: "Save",
                childName: childProfileViewModel.childName,
                recentMedicineNames: recentNames,
                millilitreAmounts: millilitreAmounts,
                initialOccurredAt: Date(),
                reminderPreferenceLoader: { medicineName in
                    model.medicationReminderPreference(for: medicineName)
                },
                requestNotificationPermission: {
                    await model.requestMedicationReminderPermission()
                }
            ) { occurredAt, medicineName, amount, unit, customUnitLabel, reminder in
                let didSave = model.logMedication(
                    occurredAt: occurredAt,
                    medicineName: medicineName,
                    amount: amount,
                    unit: unit,
                    customUnitLabel: customUnitLabel,
                    reminder: reminder
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .quickLogFood(recentNames, presets):
            FoodEditorSheetView(
                navigationTitle: "Food",
                primaryActionTitle: "Save",
                childName: childProfileViewModel.childName,
                recentFoodNames: recentNames,
                presets: presets,
                initialOccurredAt: Date(),
                updatePreset: model.updateFoodPreset,
                deletePreset: model.deleteFoodPreset,
                reorderPresets: model.reorderFoodPresets
            ) { occurredAt, foodName, amount, unit, customUnitLabel, saveAsPreset in
                let didSave = model.logFood(
                    occurredAt: occurredAt,
                    foodName: foodName,
                    amount: amount,
                    unit: unit,
                    customUnitLabel: customUnitLabel,
                    saveAsPreset: saveAsPreset
                )
                if didSave { activeEventSheet = nil }
                return didSave
            }
        case .quickLogBreastFeed:
            BreastFeedEditorSheetView(
                navigationTitle: "Breast Feed",
                primaryActionTitle: "Save",
                childName: childProfileViewModel.childName,
                initialDurationMinutes: 15,
                initialEndTime: Date(),
                initialSide: nil
            ) { durationMinutes, endTime, side, leftDurationSeconds, rightDurationSeconds in
                let didSave = model.logBreastFeed(
                    durationMinutes: durationMinutes,
                    endTime: endTime,
                    side: side,
                    leftDurationSeconds: leftDurationSeconds,
                    rightDurationSeconds: rightDurationSeconds
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .quickLogBottleFeed(smartSuggestions):
            BottleFeedEditorSheetView(
                navigationTitle: "Bottle Feed",
                primaryActionTitle: "Save",
                childName: childProfileViewModel.childName,
                preferredVolumeUnit: childProfileViewModel.child?.preferredFeedVolumeUnit ?? .milliliters,
                initialAmountMilliliters: 120,
                initialOccurredAt: Date(),
                initialMilkType: .formula,
                smartSuggestions: smartSuggestions,
                customQuickAmountsMilliliters: childProfileViewModel.child?.customBottleAmountsMilliliters,
                onSaveCustomAmounts: { model.updateBottleQuickAmounts($0) }
            ) { amountMilliliters, occurredAt, milkType in
                let didSave = model.logBottleFeed(
                    amountMilliliters: amountMilliliters,
                    occurredAt: occurredAt,
                    milkType: milkType
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .startSleep(suggestions):
            SleepEditorSheetView(
                mode: .start,
                childName: childProfileViewModel.childName,
                initialStartedAt: Date(),
                initialEndedAt: nil,
                startSuggestions: suggestions
            ) { startedAt, endedAt in
                let didSave: Bool
                if let endedAt {
                    didSave = model.logSleep(startedAt: startedAt, endedAt: endedAt)
                } else {
                    didSave = model.startSleep(startedAt: startedAt)
                }
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .logPastSleep(suggestions):
            SleepEditorSheetView(
                mode: .start,
                childName: childProfileViewModel.childName,
                initialStartedAt: Date(),
                initialEndedAt: nil,
                startSuggestions: suggestions,
                initialIncludesEndTime: true
            ) { startedAt, endedAt in
                guard let endedAt else { return false }
                let didSave = model.logSleep(startedAt: startedAt, endedAt: endedAt)
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .endSleep(id, startedAt):
            SleepEditorSheetView(
                mode: .end,
                childName: childProfileViewModel.childName,
                initialStartedAt: startedAt,
                initialEndedAt: defaultSleepEndTime(for: startedAt),
                saveAction: { updatedStartedAt, updatedEndedAt in
                    guard let updatedEndedAt else {
                        return false
                    }

                    let didSave = model.endSleep(
                        id: id,
                        startedAt: updatedStartedAt,
                        endedAt: updatedEndedAt
                    )
                    if didSave {
                        activeEventSheet = nil
                    }
                    return didSave
                },
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil
            )
        case let .quickLogNappy(type):
            NappyEditorSheetView(
                navigationTitle: "Nappy",
                primaryActionTitle: "Save",
                childName: childProfileViewModel.childName,
                initialType: type,
                initialOccurredAt: Date(),
                initialPeeVolume: nil,
                initialPooVolume: nil,
                initialPooColor: nil
            ) { updatedType, occurredAt, peeVolume, pooVolume, pooColor in
                let didSave = model.logNappy(
                    type: updatedType,
                    occurredAt: occurredAt,
                    peeVolume: peeVolume,
                    pooVolume: pooVolume,
                    pooColor: pooColor
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .editBreastFeed(id, durationMinutes, endTime, side, leftDurationSeconds, rightDurationSeconds):
            BreastFeedEditorSheetView(
                navigationTitle: "Edit Breast Feed",
                primaryActionTitle: "Update",
                childName: childProfileViewModel.childName,
                initialDurationMinutes: durationMinutes,
                initialEndTime: endTime,
                initialSide: side,
                allowsTimerMode: false,
                initialTimePreset: .custom,
                initialLeftDurationSeconds: leftDurationSeconds,
                initialRightDurationSeconds: rightDurationSeconds,
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil
            ) { updatedDuration, updatedEndTime, updatedSide, updatedLeft, updatedRight in
                let didSave = model.updateBreastFeed(
                    id: id,
                    durationMinutes: updatedDuration,
                    endTime: updatedEndTime,
                    side: updatedSide,
                    leftDurationSeconds: updatedLeft,
                    rightDurationSeconds: updatedRight
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .editBottleFeed(id, amountMilliliters, occurredAt, milkType):
            BottleFeedEditorSheetView(
                navigationTitle: "Edit Bottle Feed",
                primaryActionTitle: "Update",
                childName: childProfileViewModel.childName,
                preferredVolumeUnit: childProfileViewModel.child?.preferredFeedVolumeUnit ?? .milliliters,
                initialAmountMilliliters: amountMilliliters,
                initialOccurredAt: occurredAt,
                initialMilkType: milkType,
                initialTimePreset: .custom,
                showCustomAmountOnOpen: true,
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil
            ) { updatedAmount, updatedOccurredAt, updatedMilkType in
                let didSave = model.updateBottleFeed(
                    id: id,
                    amountMilliliters: updatedAmount,
                    occurredAt: updatedOccurredAt,
                    milkType: updatedMilkType
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .editSleep(id, startedAt, endedAt):
            SleepEditorSheetView(
                mode: .edit,
                childName: childProfileViewModel.childName,
                initialStartedAt: startedAt,
                initialEndedAt: endedAt,
                endTimeInitialPreset: .custom,
                saveAction: { updatedStartedAt, updatedEndedAt in
                    guard let updatedEndedAt else {
                        return false
                    }

                    let didSave = model.updateSleep(
                        id: id,
                        startedAt: updatedStartedAt,
                        endedAt: updatedEndedAt
                    )
                    if didSave {
                        activeEventSheet = nil
                    }
                    return didSave
                },
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil,
                resumeAction: {
                    let didResume = model.resumeSleep(id: id, startedAt: startedAt)
                    if didResume {
                        activeEventSheet = nil
                    }
                }
            )
        case let .editNappy(id, type, occurredAt, peeVolume, pooVolume, pooColor):
            NappyEditorSheetView(
                navigationTitle: "Edit Nappy",
                primaryActionTitle: "Update",
                childName: childProfileViewModel.childName,
                initialType: type,
                initialOccurredAt: occurredAt,
                initialPeeVolume: peeVolume,
                initialPooVolume: pooVolume,
                initialPooColor: pooColor,
                initialTimePreset: .custom,
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil
            ) { updatedType, updatedOccurredAt, updatedPeeVolume, updatedPooVolume, updatedPooColor in
                let didSave = model.updateNappy(
                    id: id,
                    type: updatedType,
                    occurredAt: updatedOccurredAt,
                    peeVolume: updatedPeeVolume,
                    pooVolume: updatedPooVolume,
                    pooColor: updatedPooColor
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .editBath(id, occurredAt, usedShampoo, usedSoap):
            BathEditorSheetView(
                navigationTitle: "Edit Bath",
                primaryActionTitle: "Update",
                childName: childProfileViewModel.childName,
                initialOccurredAt: occurredAt,
                initialUsedShampoo: usedShampoo,
                initialUsedSoap: usedSoap,
                initialTimePreset: .custom,
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil
            ) { updatedOccurredAt, updatedUsedShampoo, updatedUsedSoap in
                let didSave = model.updateBath(
                    id: id,
                    occurredAt: updatedOccurredAt,
                    usedShampoo: updatedUsedShampoo,
                    usedSoap: updatedUsedSoap
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .editMedication(id, occurredAt, medicineName, amount, unit, customUnitLabel):
            let pendingReminder = model.pendingMedicationReminders.first(where: {
                $0.childID == model.currentChild?.id &&
                $0.medicineName.lowercased() == medicineName.lowercased()
            })
            MedicationEditorSheetView(
                navigationTitle: "Edit Medication",
                primaryActionTitle: "Update",
                childName: childProfileViewModel.childName,
                recentMedicineNames: model.recentMedicineNames(),
                millilitreAmounts: model.medicationMillilitreAmounts(),
                initialOccurredAt: occurredAt,
                initialMedicineName: medicineName,
                initialAmount: amount,
                initialUnit: unit,
                initialCustomUnitLabel: customUnitLabel,
                initialTimePreset: .custom,
                pendingReminder: pendingReminder,
                cancelReminderAction: {
                    model.cancelMedicationReminder(medicineName: medicineName)
                },
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) {
                        activeEventSheet = nil
                    }
                } : nil
            ) { updatedOccurredAt, updatedName, updatedAmount, updatedUnit, updatedCustomUnitLabel, _ in
                let didSave = model.updateMedication(
                    id: id,
                    occurredAt: updatedOccurredAt,
                    medicineName: updatedName,
                    amount: updatedAmount,
                    unit: updatedUnit,
                    customUnitLabel: updatedCustomUnitLabel
                )
                if didSave {
                    activeEventSheet = nil
                }
                return didSave
            }
        case let .editFood(id, occurredAt, foodName, amount, unit, customUnitLabel):
            FoodEditorSheetView(
                navigationTitle: "Edit Food",
                primaryActionTitle: "Update",
                childName: childProfileViewModel.childName,
                recentFoodNames: model.recentFoodNames(),
                presets: model.foodPresets,
                initialOccurredAt: occurredAt,
                initialFoodName: foodName,
                initialAmount: amount,
                initialUnit: unit,
                initialCustomUnitLabel: customUnitLabel,
                initialTimePreset: .custom,
                deleteAction: childProfileViewModel.canManageEvents ? {
                    if model.deleteEvent(id: id) { activeEventSheet = nil }
                } : nil,
                updatePreset: model.updateFoodPreset,
                deletePreset: model.deleteFoodPreset,
                reorderPresets: model.reorderFoodPresets
            ) { updatedAt, updatedName, updatedAmount, updatedUnit, updatedCustomLabel, _ in
                let didSave = model.updateFood(
                    id: id,
                    occurredAt: updatedAt,
                    foodName: updatedName,
                    amount: updatedAmount,
                    unit: updatedUnit,
                    customUnitLabel: updatedCustomLabel
                )
                if didSave { activeEventSheet = nil }
                return didSave
            }
        }
    }

    private func defaultSleepEndTime(for startedAt: Date) -> Date {
        let now = Date()

        if startedAt > now {
            return startedAt.addingTimeInterval(1)
        }

        return max(now, startedAt.addingTimeInterval(1))
    }
}

#Preview {
    ChildWorkspaceTabView(model: ChildProfilePreviewFactory.makeModel())
}
