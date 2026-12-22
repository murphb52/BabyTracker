import BabyTrackerDomain
import BabyTrackerPersistence
@testable import BabyTrackerSync
import CloudKit
import Foundation
import Testing

@MainActor
struct CloudKitSyncEngineTests {
    @Test
    func prepareForLaunchCreatesMissingPrivateZoneBeforeLoadingRecords() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let childRepository = harness.childRepository
        let userIdentityRepository = harness.userIdentityRepository
        let membershipRepository = harness.membershipRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)

        try userIdentityRepository.saveLocalUser(localUser)
        try childRepository.saveChild(child)
        try membershipRepository.saveMembership(
            .owner(
                childID: child.id,
                userID: localUser.id,
                createdAt: child.createdAt
            )
        )

        let summary = await syncEngine.prepareForLaunch()
        let context = try childRepository.loadCloudKitChildContext(id: child.id)
        let expectedZoneID = CloudKitRecordNames.zoneID(for: child.id)

        #expect(summary.state == .upToDate)
        #expect(context?.zoneID == expectedZoneID)
        #expect(await client.createdZoneIDs == [expectedZoneID])
        #expect(!(await client.queriedZoneIDs.contains(expectedZoneID)))
        #expect(Set(await client.savedSubscriptionIDs) == Set([
            CloudKitSubscriptionIDs.databaseSubscriptionID(for: .shared),
            CloudKitSubscriptionIDs.privateZoneSubscriptionID(for: expectedZoneID)
        ]))
    }

    @Test
    func remoteNotificationRefreshDoesNotCreateDuplicateSubscriptions() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let userIdentityRepository = harness.userIdentityRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let localUser = try UserIdentity(displayName: "Alex Parent")
        try userIdentityRepository.saveLocalUser(localUser)

        _ = await syncEngine.prepareForLaunch()
        _ = await syncEngine.refreshAfterRemoteNotification()

        #expect(await client.savedSubscriptionIDs.contains(
            CloudKitSubscriptionIDs.databaseSubscriptionID(for: .shared)
        ))
        #expect(await client.savedSubscriptionIDs.filter {
            $0 == CloudKitSubscriptionIDs.databaseSubscriptionID(for: .shared)
        }.count == 1)
    }

    @Test
    func pullDoesNotOverwriteNewerLocalBottleFeedEvent() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let childRepository = harness.childRepository
        let userIdentityRepository = harness.userIdentityRepository
        let membershipRepository = harness.membershipRepository
        let eventRepository = harness.eventRepository
        let syncStateRepository = harness.syncStateRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        let membership = Membership.owner(
            childID: child.id,
            userID: localUser.id,
            createdAt: child.createdAt
        )

        try userIdentityRepository.saveLocalUser(localUser)
        try childRepository.saveChild(child)
        try membershipRepository.saveMembership(membership)

        // Ensure `pullKnownChildZones()` pulls (not pushes) by pre-saving the CloudKit context.
        let zoneID = CloudKitRecordNames.zoneID(for: child.id)
        let context = CloudKitChildContext(
            childID: child.id,
            zoneID: zoneID,
            databaseScope: .private
        )
        try childRepository.saveCloudKitChildContext(context)

        // Seed the spy with a known zone so `recordZoneChanges` succeeds.
        try await client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .private
        )

        let eventID = UUID()
        let localOccurredAt = Date(timeIntervalSince1970: 9_000)
        let remoteOccurredAt = Date(timeIntervalSince1970: 9_000 + 2_400)
        let localUpdatedAt = Date(timeIntervalSince1970: 10_000)
        let remoteUpdatedAt = Date(timeIntervalSince1970: 9_500)
        let remoteUpdatedBy = UUID()

        let localEvent = try BottleFeedEvent(
            metadata: EventMetadata(
                id: eventID,
                childID: child.id,
                occurredAt: localOccurredAt,
                createdAt: localOccurredAt,
                createdBy: localUser.id,
                updatedAt: localUpdatedAt,
                updatedBy: localUser.id
            ),
            amountMilliliters: 120
        )

        try eventRepository.saveEvent(.bottleFeed(localEvent))

        // Only the edited event should be pending; all other sync states should appear up-to-date.
        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .child, recordID: child.id, childID: child.id),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )
        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .user, recordID: localUser.id),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )
        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .membership, recordID: membership.id, childID: membership.childID),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )

        #expect(
            (try syncStateRepository.loadPendingRecords()).contains(where: { $0.recordType == .bottleFeedEvent })
        )

        let remoteEvent = try BottleFeedEvent(
            metadata: EventMetadata(
                id: eventID,
                childID: child.id,
                occurredAt: remoteOccurredAt,
                createdAt: remoteOccurredAt,
                createdBy: localUser.id,
                updatedAt: remoteUpdatedAt,
                updatedBy: remoteUpdatedBy
            ),
            amountMilliliters: 120
        )

        let remoteRecord = CloudKitRecordMapper.eventRecord(
            from: .bottleFeed(remoteEvent),
            zoneID: zoneID
        )
        _ = try await client.modifyRecords(
            saving: [remoteRecord],
            deleting: [],
            databaseScope: .private,
            savePolicy: .changedKeys,
            atomically: true
        )

        _ = await syncEngine.refreshAfterLocalWrite()

        let reloadedEvent = try #require(try eventRepository.loadEvent(id: eventID))
        switch reloadedEvent {
        case let .bottleFeed(feed):
            #expect(feed.metadata.occurredAt == localOccurredAt)
        default:
            Issue.record("Expected a bottle feed event")
        }

        let pendingAfterRefresh = try syncStateRepository.loadPendingRecords()
        #expect(!pendingAfterRefresh.contains { $0.recordType == .bottleFeedEvent })
        let finalPrivateBatch = try #require((await client.savedRecordBatches).last(where: { $0.databaseScope == .private }))
        #expect(Set(finalPrivateBatch.recordTypes) == ["UserIdentity", "BottleFeedEvent"])
        let finalPrivateSavePolicy = try #require((await client.savedRecordBatches).last(where: { $0.databaseScope == .private })?.savePolicy)
        #expect(finalPrivateSavePolicy == .ifServerRecordUnchanged)
    }

    @Test
    func forcePullAcceptedSharePerformsFullSharedZoneFetchAndSavesRecordsLocally() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let childRepository = harness.childRepository
        let userIdentityRepository = harness.userIdentityRepository
        let membershipRepository = harness.membershipRepository
        let eventRepository = harness.eventRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let owner = try UserIdentity(displayName: "Sam Owner")
        let child = try Child(name: "Robin", createdBy: owner.id)
        let ownerMembership = Membership.owner(
            childID: child.id,
            userID: owner.id,
            createdAt: child.createdAt
        )
        let event = try BottleFeedEvent(
            metadata: EventMetadata(
                childID: child.id,
                occurredAt: child.createdAt.addingTimeInterval(600),
                createdAt: child.createdAt.addingTimeInterval(600),
                createdBy: owner.id
            ),
            amountMilliliters: 150
        )

        let zoneID = CKRecordZone.ID(zoneName: "child-\(child.id.uuidString)", ownerName: "owner-record-name")
        let rootRecordID = CKRecord.ID(recordName: "child.\(child.id.uuidString)", zoneID: zoneID)

        try await client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .shared
        )
        _ = try await client.modifyRecords(
            saving: [
                CloudKitRecordMapper.childRecord(from: child, zoneID: zoneID),
                CloudKitRecordMapper.userRecord(from: owner, zoneID: zoneID),
                CloudKitRecordMapper.membershipRecord(from: ownerMembership, zoneID: zoneID),
                CloudKitRecordMapper.eventRecord(from: .bottleFeed(event), zoneID: zoneID)
            ],
            deleting: [],
            databaseScope: .shared,
            savePolicy: .changedKeys,
            atomically: true
        )

        try await syncEngine.forcePullAcceptedShare(
            zoneID: zoneID,
            shareRecordName: CKRecordNameZoneWideShare
        )

        let savedChild = try #require(try childRepository.loadChild(id: child.id))
        let savedOwner = try #require(try userIdentityRepository.loadUsers(for: [owner.id]).first)
        let savedMemberships = try membershipRepository.loadMemberships(for: child.id)
        let savedEvent = try #require(try eventRepository.loadEvent(id: event.id))
        let savedContext = try #require(try childRepository.loadCloudKitChildContext(id: child.id))

        #expect(savedChild.name == child.name)
        #expect(savedOwner.displayName == owner.displayName)
        #expect(savedMemberships.contains(where: { $0.id == ownerMembership.id }))
        #expect(savedContext.zoneID == zoneID)
        #expect(savedContext.databaseScope == .shared)
        switch savedEvent {
        case let .bottleFeed(feed):
            #expect(feed.amountMilliliters == 150)
        default:
            Issue.record("Expected a bottle feed event")
        }

        let zoneRequests = await client.zoneChangeRequests
        #expect(zoneRequests.contains(where: {
            $0.zoneID == zoneID &&
            $0.databaseScope == .shared &&
            $0.tokenWasNil
        }))
    }

    @Test
    func localWriteRefreshPullsRemoteCaregiverEventsFromPrivateZone() async throws {
        // Verifies that a localWrite refresh surfaces caregiver events from the owner's
        // private zone. No anchor is stored in this test so the zone pull is a full
        // initial fetch (tokenWasNil). In practice subsequent syncs use the stored token
        // for incremental pulls.
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let childRepository = harness.childRepository
        let userIdentityRepository = harness.userIdentityRepository
        let membershipRepository = harness.membershipRepository
        let eventRepository = harness.eventRepository
        let syncStateRepository = harness.syncStateRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let owner = try UserIdentity(displayName: "Owner")
        let caregiver = try UserIdentity(displayName: "Caregiver")
        let child = try Child(name: "Test 3", createdBy: owner.id)
        let ownerMembership = Membership.owner(
            childID: child.id,
            userID: owner.id,
            createdAt: child.createdAt
        )
        let caregiverMembership = Membership(
            childID: child.id,
            userID: caregiver.id,
            role: .caregiver,
            status: .active,
            invitedAt: child.createdAt,
            acceptedAt: child.createdAt
        )
        let ownerEvent = try NappyEvent(
            metadata: EventMetadata(
                childID: child.id,
                occurredAt: child.createdAt.addingTimeInterval(60),
                createdAt: child.createdAt.addingTimeInterval(60),
                createdBy: owner.id
            ),
            type: .mixed
        )
        let caregiverEvent = try BottleFeedEvent(
            metadata: EventMetadata(
                childID: child.id,
                occurredAt: child.createdAt.addingTimeInterval(120),
                createdAt: child.createdAt.addingTimeInterval(120),
                createdBy: caregiver.id
            ),
            amountMilliliters: 90
        )

        let zoneID = CloudKitRecordNames.zoneID(for: child.id)
        let childRecord = CloudKitRecordMapper.childRecord(from: child, zoneID: zoneID)
        let share = CKShare(recordZoneID: zoneID)

        try userIdentityRepository.saveLocalUser(owner)
        try userIdentityRepository.saveUser(caregiver)
        try childRepository.saveChild(child)
        try membershipRepository.saveCloudKitMembership(ownerMembership)
        try membershipRepository.saveCloudKitMembership(caregiverMembership)
        try eventRepository.saveEvent(.nappy(ownerEvent))
        try childRepository.saveCloudKitChildContext(
            CloudKitChildContext(
                childID: child.id,
                zoneID: zoneID,
                shareRecordName: nil,
                databaseScope: .private
            )
        )

        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .child, recordID: child.id, childID: child.id),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )
        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .membership, recordID: ownerMembership.id, childID: child.id),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )
        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .membership, recordID: caregiverMembership.id, childID: child.id),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )
        try syncStateRepository.updateSyncState(
            for: SyncRecordReference(recordType: .nappyEvent, recordID: ownerEvent.id, childID: child.id),
            state: .upToDate,
            lastSyncedAt: .now,
            lastSyncErrorCode: nil
        )

        try await client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .private
        )
        _ = try await client.modifyRecords(
            saving: [
                childRecord,
                share,
                CloudKitRecordMapper.userRecord(from: owner, zoneID: zoneID),
                CloudKitRecordMapper.userRecord(from: caregiver, zoneID: zoneID),
                CloudKitRecordMapper.membershipRecord(from: ownerMembership, zoneID: zoneID),
                CloudKitRecordMapper.membershipRecord(from: caregiverMembership, zoneID: zoneID),
                CloudKitRecordMapper.eventRecord(from: .nappy(ownerEvent), zoneID: zoneID),
                CloudKitRecordMapper.eventRecord(from: .bottleFeed(caregiverEvent), zoneID: zoneID)
            ],
            deleting: [],
            databaseScope: .private,
            savePolicy: .changedKeys,
            atomically: true
        )

        await client.resetSavedRecordBatches()
        _ = await syncEngine.refreshAfterLocalWrite()

        let savedCaregiverEvent = try #require(try eventRepository.loadEvent(id: caregiverEvent.id))
        switch savedCaregiverEvent {
        case let .bottleFeed(event):
            #expect(event.amountMilliliters == 90)
        default:
            Issue.record("Expected caregiver bottle feed event")
        }

        let zoneRequests = await client.zoneChangeRequests
        #expect(zoneRequests.contains(where: {
            $0.zoneID == zoneID &&
            $0.databaseScope == .private &&
            $0.tokenWasNil
        }))
        let finalPrivateBatch = try #require((await client.savedRecordBatches).last(where: { $0.databaseScope == .private }))
        #expect(Set(finalPrivateBatch.recordTypes) == ["UserIdentity"])
        let finalPrivateSavePolicy = try #require((await client.savedRecordBatches).last(where: { $0.databaseScope == .private })?.savePolicy)
        #expect(finalPrivateSavePolicy == .ifServerRecordUnchanged)
    }

    @Test
    func prepareShareUploadsOnlyChildRecordBeforeCreatingZoneShareWhenChildIsMissingRemotely() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let childRepository = harness.childRepository
        let userIdentityRepository = harness.userIdentityRepository
        let membershipRepository = harness.membershipRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let owner = try UserIdentity(displayName: "Sam Owner")
        let child = try Child(name: "Robin", createdBy: owner.id)
        let ownerMembership = Membership.owner(
            childID: child.id,
            userID: owner.id,
            createdAt: child.createdAt
        )
        let zoneID = CloudKitRecordNames.zoneID(for: child.id)

        try userIdentityRepository.saveLocalUser(owner)
        try childRepository.saveChild(child)
        try membershipRepository.saveMembership(ownerMembership)
        try childRepository.saveCloudKitChildContext(
            CloudKitChildContext(
                childID: child.id,
                zoneID: zoneID,
                shareRecordName: nil,
                databaseScope: .private
            )
        )

        try await client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .private
        )
        await client.resetSavedRecordBatches()

        let presentation = try await syncEngine.prepareShare(for: child.id)

        #expect(presentation.share.recordID.recordName == CKRecordNameZoneWideShare)

        let privateBatches = await client.savedRecordBatches.filter { $0.databaseScope == .private }
        #expect(privateBatches.count == 2)
        #expect(privateBatches.map(\.recordTypes) == [["Child"], ["cloudkit.share"]])
    }

    @Test
    func prepareShareCreatesOnlyZoneShareWhenChildRecordAlreadyExistsRemotely() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let childRepository = harness.childRepository
        let userIdentityRepository = harness.userIdentityRepository
        let membershipRepository = harness.membershipRepository
        let client = harness.client
        let syncEngine = harness.syncEngine

        let owner = try UserIdentity(displayName: "Sam Owner")
        let child = try Child(name: "Robin", createdBy: owner.id)
        let ownerMembership = Membership.owner(
            childID: child.id,
            userID: owner.id,
            createdAt: child.createdAt
        )
        let zoneID = CloudKitRecordNames.zoneID(for: child.id)

        try userIdentityRepository.saveLocalUser(owner)
        try childRepository.saveChild(child)
        try membershipRepository.saveMembership(ownerMembership)
        try childRepository.saveCloudKitChildContext(
            CloudKitChildContext(
                childID: child.id,
                zoneID: zoneID,
                shareRecordName: nil,
                databaseScope: .private
            )
        )

        try await client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .private
        )
        _ = try await client.modifyRecords(
            saving: [CloudKitRecordMapper.childRecord(from: child, zoneID: zoneID)],
            deleting: [],
            databaseScope: .private,
            savePolicy: .changedKeys,
            atomically: true
        )
        await client.resetSavedRecordBatches()

        let presentation = try await syncEngine.prepareShare(for: child.id)

        #expect(presentation.share.recordID.recordName == CKRecordNameZoneWideShare)

        let privateBatches = await client.savedRecordBatches.filter { $0.databaseScope == .private }
        #expect(privateBatches.count == 1)
        #expect(privateBatches.first?.recordTypes == ["cloudkit.share"])
    }

    // MARK: - Background refresh reporting

    @Test
    func refreshReportsNoRemoteChangesWhenNothingIsPulled() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        try harness.userIdentityRepository.saveLocalUser(localUser)

        let summary = await harness.syncEngine.refreshAfterRemoteNotification()

        #expect(summary.didApplyRemoteChanges == false)
        #expect(harness.syncEngine.remoteEventChangeCount == 0)
    }

    @Test
    func refreshReportsRemoteChangesWhenRecordsArePulled() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)

        try await harness.seedRemoteBottleFeed(
            child: child,
            authoredBy: UUID(),
            occurredAt: Date(timeIntervalSince1970: 9_000)
        )

        let summary = await harness.syncEngine.refreshAfterRemoteNotification()

        #expect(summary.didApplyRemoteChanges)
        #expect(harness.syncEngine.remoteEventChangeCount == 1)
    }

    @Test
    func pullingBackThisDevicesOwnUploadIsNotARemoteEventChange() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)
        try harness.membershipRepository.saveMembership(
            .owner(childID: child.id, userID: localUser.id, createdAt: child.createdAt)
        )
        _ = await harness.syncEngine.refreshForeground()

        let event = try BottleFeedEvent(
            metadata: EventMetadata(childID: child.id, occurredAt: .now, createdBy: localUser.id),
            amountMilliliters: 120
        )
        try harness.eventRepository.saveEvent(.bottleFeed(event))

        let uploadSummary = await harness.syncEngine.refreshAfterLocalWrite()
        _ = await harness.syncEngine.refreshForeground()

        #expect(uploadSummary.didApplyRemoteChanges)
        #expect(harness.syncEngine.remoteEventChangeCount == 0)
    }

    @Test
    func aRemoteDateRoundedInStorageIsNotARemoteEventChange() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)
        let zoneID = try await harness.seedRemoteBottleFeed(
            child: child,
            authoredBy: localUser.id,
            occurredAt: Date(timeIntervalSince1970: 9_000)
        )
        _ = await harness.syncEngine.refreshForeground()
        let changeCount = harness.syncEngine.remoteEventChangeCount
        let stored = try #require(try harness.eventRepository.loadTimeline(for: child.id, includingDeleted: false).first)

        func upload(_ amount: Int, updatedAfter interval: TimeInterval) async throws {
            var metadata = stored.metadata
            metadata.markUpdated(at: metadata.updatedAt.addingTimeInterval(interval), by: localUser.id)
            let event = try BottleFeedEvent(metadata: metadata, amountMilliliters: amount)
            _ = try await harness.client.modifyRecords(
                saving: [CloudKitRecordMapper.eventRecord(from: .bottleFeed(event), zoneID: zoneID)],
                deleting: [],
                databaseScope: .private,
                savePolicy: .changedKeys,
                atomically: true
            )
        }

        try await upload(120, updatedAfter: 0.0005)
        _ = await harness.syncEngine.refreshForeground()
        #expect(harness.syncEngine.remoteEventChangeCount == changeCount)

        try await upload(150, updatedAfter: 60)
        _ = await harness.syncEngine.refreshForeground()
        #expect(harness.syncEngine.remoteEventChangeCount == changeCount + 1)
    }

    @Test
    func aLaterRefreshKeepsCaregiverChangesCollectedByThePush() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)

        try await harness.seedRemoteBottleFeed(
            child: child,
            authoredBy: UUID(),
            occurredAt: Date(timeIntervalSince1970: 9_000)
        )

        _ = await harness.syncEngine.refreshAfterRemoteNotification()

        // Any refresh arriving before the caller drained the collected changes
        // used to clear them, so the caregiver never saw the "someone logged a
        // feed" notification the push had just produced.
        _ = await harness.syncEngine.refreshForeground()

        let changes = harness.syncEngine.consumeRemoteCaregiverEventChanges()

        #expect(changes.count == 1)
        #expect(harness.syncEngine.consumeRemoteCaregiverEventChanges().isEmpty)
    }

    @Test
    func aStalledRefreshTimesOutAndDoesNotBlockLaterRefreshes() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        try harness.userIdentityRepository.saveLocalUser(localUser)

        // A CloudKit request that never returns used to hold the refresh queue
        // forever, so every later sync waited behind it until the app was killed.
        await harness.client.setStallsAccountStatus(true)
        harness.syncEngine.requestTimeout = .milliseconds(200)
        let stalledSummary = await harness.syncEngine.refreshForeground()

        // Restore the normal deadline so a slow CI machine can't time out
        // the follow-up pass as well.
        await harness.client.setStallsAccountStatus(false)
        harness.syncEngine.requestTimeout = .seconds(120)
        let nextSummary = await harness.syncEngine.refreshForeground()

        #expect(stalledSummary.state == .failed)
        #expect(stalledSummary.lastErrorDescription == "Sync took too long. It will try again on the next refresh.")
        // A fixture with no child leaves the local user unpushed, so success
        // reads as pending rather than up to date — what matters is no failure.
        #expect(nextSummary.state != .failed)
    }

    @Test
    func anExpiredSharedDatabaseTokenFallsBackToAFullFetch() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.syncStateRepository.saveAnchor(
            SyncAnchor(databaseScope: .shared, tokenData: Data([1, 2, 3]), lastSyncAt: .now)
        )
        await harness.client.setExpiresDatabaseChangeTokens(true)

        let summary = await harness.syncEngine.refreshForeground()

        #expect(summary.state != .failed)
        #expect(await harness.client.databaseChangeTokenWasNil == [false, true])
    }

    @Test
    func aPushCutShortKeepsTheBatchesAlreadySaved() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)
        try harness.membershipRepository.saveMembership(
            .owner(childID: child.id, userID: localUser.id, createdAt: child.createdAt)
        )
        let zoneID = CloudKitRecordNames.zoneID(for: child.id)
        try harness.childRepository.saveCloudKitChildContext(
            CloudKitChildContext(childID: child.id, zoneID: zoneID, databaseScope: .private)
        )
        try await harness.client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .private
        )

        // Enough records for two upload batches of up to 400.
        for index in 0..<401 {
            let occurredAt = child.createdAt.addingTimeInterval(TimeInterval(index * 60))
            let event = try BottleFeedEvent(
                metadata: EventMetadata(
                    childID: child.id,
                    occurredAt: occurredAt,
                    createdAt: occurredAt,
                    createdBy: localUser.id
                ),
                amountMilliliters: 120
            )
            try harness.eventRepository.saveEvent(.bottleFeed(event))
        }
        let pendingBefore = try harness.syncStateRepository.loadPendingRecords().count

        // The first batch saves, the second hangs until the pass is cancelled.
        await harness.client.stallModifyRecords(afterCalls: 1)
        harness.syncEngine.requestTimeout = .milliseconds(200)
        _ = await harness.syncEngine.refreshAfterLocalWrite()

        let pendingAfter = try harness.syncStateRepository.loadPendingRecords().count
        #expect(pendingAfter == pendingBefore - 400)
    }

    @Test
    func aDownloadCutShortResumesFromTheLastSavedPage() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)
        for index in 0..<3 {
            try await harness.seedRemoteBottleFeed(
                child: child,
                authoredBy: UUID(),
                occurredAt: Date(timeIntervalSince1970: 9_000 + TimeInterval(index * 60))
            )
        }

        // The first page downloads, the second hangs until the pass is cancelled.
        await harness.client.pageZoneChanges(pageSize: 2)
        await harness.client.stallZoneChanges(afterCalls: 1)
        harness.syncEngine.requestTimeout = .milliseconds(200)
        let cutShortSummary = await harness.syncEngine.forceFullRefresh()

        #expect(cutShortSummary.state == .failed)
        #expect(try harness.eventRepository.loadTimeline(for: child.id, includingDeleted: false).count == 2)

        await harness.client.stallZoneChanges(afterCalls: nil)
        harness.syncEngine.requestTimeout = .seconds(120)
        let resumedSummary = await harness.syncEngine.refreshForeground()

        #expect(resumedSummary.state != .failed)
        #expect(try harness.eventRepository.loadTimeline(for: child.id, includingDeleted: false).count == 3)
        // Only the very first request was a full fetch — the retry resumed.
        #expect(await harness.client.zoneChangeRequests.map(\.tokenWasNil) == [true, false, false])
    }

    // MARK: - Nothing to upload

    @Test
    func aRefreshWithNoLocalChangesUploadsNothing() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        // With change tokens, the second refresh has nothing to pull. A pull of
        // this device's own profile would hide an unnecessary pending mark.
        await harness.client.pageZoneChanges(pageSize: 100)
        _ = try await harness.seedSyncedFamily()

        _ = await harness.syncEngine.refreshForeground()

        #expect(await harness.client.savedRecordBatches.isEmpty)
    }

    @Test
    func aNewChildsZoneReceivesTheLocalUsersProfile() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()

        // The profile is already synced to the first child's zone, so nothing
        // else marks it as pending for the second one.
        let secondChild = try Child(name: "Robin", createdBy: family.owner.id)
        try harness.childRepository.saveChild(secondChild)
        try harness.membershipRepository.saveMembership(
            .owner(childID: secondChild.id, userID: family.owner.id, createdAt: secondChild.createdAt)
        )
        _ = await harness.syncEngine.refreshAfterLocalWrite()

        let userRecordID = CloudKitRecordNames.userRecordID(
            userID: family.owner.id,
            zoneID: CloudKitRecordNames.zoneID(for: secondChild.id)
        )
        #expect(await harness.client.record(withID: userRecordID) != nil)
    }

    @Test
    func repairingAMembershipDoesNotUploadTheWholeHistory() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        try harness.saveSyncedBottleFeed(childID: family.child.id, authoredBy: family.owner.id)

        // Onboarding again gives this device a new local user.
        let newUser = try UserIdentity(displayName: "Alex Parent")
        try harness.userIdentityRepository.saveLocalUser(newUser)
        _ = await harness.syncEngine.refreshForeground()

        let uploadedTypes = await harness.client.savedRecordBatches.flatMap(\.recordTypes)
        let memberships = try harness.membershipRepository.loadMemberships(for: family.child.id)
        #expect(memberships.map(\.userID) == [newUser.id])
        #expect(Set(uploadedTypes) == ["Membership", "UserIdentity"])
        #expect(try harness.syncStateRepository.loadPendingRecords().isEmpty)
    }

    // MARK: - Changes that must not be lost

    @Test
    func anEditMadeDuringAnUploadIsUploadedNext() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        let event = try harness.makeBottleFeed(childID: family.child.id, authoredBy: family.owner.id, amount: 90)
        let editedEvent = try event.updating(
            amountMilliliters: 150,
            occurredAt: event.metadata.occurredAt,
            milkType: event.milkType,
            updatedAt: event.metadata.updatedAt.addingTimeInterval(60),
            updatedBy: family.owner.id
        )
        try harness.eventRepository.saveEvent(.bottleFeed(event))

        let eventRepository = harness.eventRepository
        await harness.client.duringNextUpload {
            try eventRepository.saveEvent(.bottleFeed(editedEvent))
        }
        _ = await harness.syncEngine.refreshAfterLocalWrite()

        let pendingAfterFirstUpload = try harness.syncStateRepository.loadPendingRecords()
        #expect(pendingAfterFirstUpload.map(\.recordID) == [event.id])

        _ = await harness.syncEngine.refreshAfterLocalWrite()

        let recordID = CloudKitRecordNames.bottleFeedRecordID(eventID: event.id, zoneID: family.zoneID)
        #expect(await harness.client.record(withID: recordID)?["amountMilliliters"] as? Int == 150)
        #expect(try harness.syncStateRepository.loadPendingRecords().isEmpty)
    }

    @Test
    func aTokenSavedByAnOlderVersionTriggersOneFullDownload() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        try await harness.seedRemoteBottleFeed(
            child: family.child,
            authoredBy: UUID(),
            occurredAt: Date(timeIntervalSince1970: 9_000)
        )

        // The older version skipped a record it didn't know, then moved its
        // token past it.
        await harness.client.pageZoneChanges(pageSize: 100)
        try harness.syncStateRepository.saveAnchor(
            SyncAnchor(databaseScope: .private, zoneID: family.zoneID, tokenData: Data("100".utf8))
        )
        await harness.client.resetZoneChangeRequests()

        _ = await harness.syncEngine.refreshForeground()
        _ = await harness.syncEngine.refreshForeground()

        #expect(await harness.client.zoneChangeRequests.map(\.tokenWasNil) == [true, false])
        #expect(try harness.eventRepository.loadTimeline(for: family.child.id, includingDeleted: false).count == 1)
    }

    // MARK: - Downloading history again

    @Test
    func aFullySyncedHistoryHasNothingToDownloadAgain() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        _ = try await harness.seedSyncedFamily()
        _ = await harness.syncEngine.refreshForeground()

        #expect(try harness.syncEngine.loadHistoryDownloadProgress() == nil)
    }

    @Test
    func aFirstDownloadIsNotReportedAsDownloadingAgain() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let localUser = try UserIdentity(displayName: "Alex Parent")
        let child = try Child(name: "Poppy", createdBy: localUser.id)
        try harness.userIdentityRepository.saveLocalUser(localUser)
        try harness.childRepository.saveChild(child)
        try await harness.seedRemoteBottleFeeds(3, child: child)
        await harness.client.pageZoneChanges(pageSize: 1)
        var reports: [HistoryDownloadProgress] = []
        harness.syncEngine.onHistoryDownloadProgress = { reports.append($0) }

        #expect(try harness.syncEngine.loadHistoryDownloadProgress() == nil)
        _ = await harness.syncEngine.refreshForeground()

        #expect(reports.isEmpty)
    }

    @Test
    func downloadingHistoryAgainReportsProgressAfterEachPage() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        _ = try await harness.seedSyncedHistoryOfTenRecords()
        var reports: [HistoryDownloadProgress] = []
        harness.syncEngine.onHistoryDownloadProgress = { reports.append($0) }

        try harness.syncEngine.requireHistoryDownload()
        let progressBeforeSync = try harness.syncEngine.loadHistoryDownloadProgress()
        await harness.client.pageZoneChanges(pageSize: 4)
        _ = await harness.syncEngine.refreshForeground()

        #expect(progressBeforeSync == HistoryDownloadProgress(recordCount: 10, remainingRecordCount: 10))
        #expect(reports.map(\.remainingRecordCount) == [6, 2])
        #expect(try harness.syncEngine.loadHistoryDownloadProgress() == nil)
    }

    @Test
    func aHistoryDownloadCutShortIsRememberedAndResumed() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        _ = try await harness.seedSyncedHistoryOfTenRecords()
        try harness.syncEngine.requireHistoryDownload()
        await harness.client.resetZoneChangeRequests()

        await harness.client.pageZoneChanges(pageSize: 4)
        await harness.client.stallZoneChanges(afterCalls: 1)
        harness.syncEngine.requestTimeout = .milliseconds(200)
        _ = await harness.syncEngine.refreshForeground()

        #expect(
            try harness.syncEngine.loadHistoryDownloadProgress()
                == HistoryDownloadProgress(recordCount: 10, remainingRecordCount: 6)
        )

        await harness.client.stallZoneChanges(afterCalls: nil)
        harness.syncEngine.requestTimeout = .seconds(120)
        _ = await harness.syncEngine.refreshForeground()

        #expect(try harness.syncEngine.loadHistoryDownloadProgress() == nil)
        // One full fetch and its stalled second page, then the last two pages.
        #expect(await harness.client.zoneChangeRequests.map(\.tokenWasNil) == [true, false, false, false])
    }

    @Test
    func anUnreadableRecordDoesNotStopThePull() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        let unreadableRecord = CKRecord(
            recordType: CloudKitConfiguration.bottleFeedRecordType,
            recordID: CloudKitRecordNames.bottleFeedRecordID(eventID: UUID(), zoneID: family.zoneID)
        )
        await harness.client.seed([unreadableRecord])
        try await harness.seedRemoteBottleFeed(
            child: family.child,
            authoredBy: UUID(),
            occurredAt: Date(timeIntervalSince1970: 9_000)
        )

        let summary = await harness.syncEngine.refreshForeground()

        #expect(summary.state == .upToDate)
        #expect(try harness.eventRepository.loadTimeline(for: family.child.id, includingDeleted: false).count == 1)
    }

    @Test
    func aCaregiverMembershipCanArriveBeforeTheOwners() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }

        let child = try Child(name: "Poppy", createdBy: UUID())
        let zoneID = CloudKitRecordNames.zoneID(for: child.id)
        let caregiverMembership = Membership(
            childID: child.id,
            userID: UUID(),
            role: .caregiver,
            status: .active,
            invitedAt: child.createdAt,
            acceptedAt: child.createdAt
        )
        try harness.childRepository.saveChild(child)
        try harness.childRepository.saveCloudKitChildContext(
            CloudKitChildContext(childID: child.id, zoneID: zoneID, databaseScope: .private)
        )
        try await harness.client.modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)],
            deleting: [],
            databaseScope: .private
        )
        await harness.client.seed([
            CloudKitRecordMapper.membershipRecord(from: caregiverMembership, zoneID: zoneID),
        ])

        let summary = await harness.syncEngine.refreshForeground()

        #expect(summary.state != .failed)
        #expect(try harness.membershipRepository.loadMemberships(for: child.id) == [caregiverMembership])
    }

    @Test
    func aRecordThatFailedToDownloadIsRequestedAgain() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        try await harness.seedRemoteBottleFeed(
            child: family.child,
            authoredBy: UUID(),
            occurredAt: Date(timeIntervalSince1970: 9_000)
        )

        await harness.client.setFailsBottleFeedDownloads(true)
        _ = await harness.syncEngine.refreshForeground()

        #expect(try harness.eventRepository.loadTimeline(for: family.child.id, includingDeleted: false).count == 1)
    }

    @Test
    func aPullKeepsAPendingChildEdit() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        var editedChild = family.child
        editedChild.name = "Poppy Rose"
        editedChild.updatedAt = family.child.updatedAt.addingTimeInterval(60)
        try harness.childRepository.saveChild(editedChild)

        _ = await harness.syncEngine.refreshForeground()

        let recordID = CloudKitRecordNames.childRecordID(childID: family.child.id, zoneID: family.zoneID)
        let remoteRecord = await harness.client.record(withID: recordID)
        #expect(try harness.childRepository.loadChild(id: family.child.id) == editedChild)
        #expect(remoteRecord?["name"] as? String == "Poppy Rose")
        #expect(remoteRecord?["updatedAt"] as? Date == editedChild.updatedAt)
    }

    @Test
    func aNewerRemoteChildReplacesAnOlderPendingEdit() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        var localChild = family.child
        localChild.name = "Older name"
        localChild.updatedAt = family.child.updatedAt.addingTimeInterval(60)
        var remoteChild = family.child
        remoteChild.name = "Newer name"
        remoteChild.updatedAt = family.child.updatedAt.addingTimeInterval(120)
        try harness.childRepository.saveChild(localChild)
        await harness.client.seed([
            CloudKitRecordMapper.childRecord(from: remoteChild, zoneID: family.zoneID),
        ])

        _ = await harness.syncEngine.refreshForeground()

        #expect(try harness.childRepository.loadChild(id: family.child.id)?.name == "Newer name")
    }

    @Test
    func aPullKeepsAPendingProfileEdit() async throws {
        let harness = SyncEngineHarness()
        defer { harness.cleanUp() }
        let family = try await harness.seedSyncedFamily()
        var editedUser = try #require(try harness.userIdentityRepository.loadLocalUser())
        editedUser = try editedUser.updating(
            displayName: "Alexandra",
            cloudKitUserRecordName: editedUser.cloudKitUserRecordName
        )
        try harness.userIdentityRepository.saveLocalUser(editedUser)

        _ = await harness.syncEngine.refreshForeground()

        let recordID = CloudKitRecordNames.userRecordID(userID: family.owner.id, zoneID: family.zoneID)
        #expect(try harness.userIdentityRepository.loadLocalUser()?.displayName == "Alexandra")
        #expect(await harness.client.record(withID: recordID)?["displayName"] as? String == "Alexandra")
    }
}

// MARK: - Test Harness

extension CloudKitSyncEngineTests {
    /// Encapsulates the full sync-engine stack needed by these tests.
    /// Uses protocol-based in-memory test doubles so that the sync engine's
    /// orchestration logic is tested in isolation without a SwiftData stack.
    @MainActor
    fileprivate struct SyncEngineHarness {
        let childRepository: InMemoryChildRepository
        let userIdentityRepository: InMemoryUserIdentityRepository
        let membershipRepository: InMemoryMembershipRepository
        let eventRepository: InMemoryEventRepository
        let syncStateRepository: InMemorySyncStateRepository
        let recordMetadataRepository: InMemoryCloudKitRecordMetadataRepository
        let client: CloudKitClientSpy
        let syncEngine: CloudKitSyncEngine

        init() {
            let store = InMemoryStore()
            self.childRepository = InMemoryChildRepository(store: store)
            self.userIdentityRepository = InMemoryUserIdentityRepository(store: store)
            self.membershipRepository = InMemoryMembershipRepository(store: store)
            self.eventRepository = InMemoryEventRepository(store: store)
            self.syncStateRepository = InMemorySyncStateRepository(store: store)
            self.recordMetadataRepository = InMemoryCloudKitRecordMetadataRepository()
            self.client = CloudKitClientSpy()
            self.syncEngine = CloudKitSyncEngine(
                childRepository: childRepository,
                userIdentityRepository: userIdentityRepository,
                membershipRepository: membershipRepository,
                eventRepository: eventRepository,
                syncStateRepository: syncStateRepository,
                recordMetadataRepository: recordMetadataRepository,
                client: client
            )
        }

        func cleanUp() {}

        /// Creates a child with an owner and syncs them, leaving nothing pending.
        func seedSyncedFamily() async throws -> (owner: UserIdentity, child: Child, zoneID: CKRecordZone.ID) {
            let createdAt = Date(timeIntervalSince1970: 1_000)
            let owner = try UserIdentity(displayName: "Alex Parent", createdAt: createdAt)
            let child = try Child(name: "Poppy", createdAt: createdAt, createdBy: owner.id)
            try userIdentityRepository.saveLocalUser(owner)
            try childRepository.saveChild(child)
            try membershipRepository.saveMembership(
                .owner(childID: child.id, userID: owner.id, createdAt: createdAt)
            )

            let summary = await syncEngine.refreshAfterLocalWrite()
            try #require(summary.state == .upToDate)
            await client.resetSavedRecordBatches()

            return (owner, child, CloudKitRecordNames.zoneID(for: child.id))
        }

        func makeBottleFeed(childID: UUID, authoredBy authorID: UUID, amount: Int) throws -> BottleFeedEvent {
            let occurredAt = Date(timeIntervalSince1970: 9_000)
            return try BottleFeedEvent(
                metadata: EventMetadata(
                    childID: childID,
                    occurredAt: occurredAt,
                    createdAt: occurredAt,
                    createdBy: authorID
                ),
                amountMilliliters: amount
            )
        }

        func saveSyncedBottleFeed(childID: UUID, authoredBy authorID: UUID) throws {
            let event = try makeBottleFeed(childID: childID, authoredBy: authorID, amount: 120)
            try eventRepository.saveEvent(.bottleFeed(event))
            try syncStateRepository.updateSyncState(
                for: SyncRecordReference(recordType: .bottleFeedEvent, recordID: event.id, childID: childID),
                state: .upToDate,
                lastSyncedAt: .now,
                lastSyncErrorCode: nil
            )
        }

        /// Syncs a family's child, owner and membership plus seven events.
        func seedSyncedHistoryOfTenRecords() async throws -> Child {
            let family = try await seedSyncedFamily()
            try await seedRemoteBottleFeeds(7, child: family.child)
            let summary = await syncEngine.forceFullRefresh()
            try #require(summary.state == .upToDate)
            return family.child
        }

        func seedRemoteBottleFeeds(_ count: Int, child: Child) async throws {
            for index in 0..<count {
                try await seedRemoteBottleFeed(
                    child: child,
                    authoredBy: UUID(),
                    occurredAt: Date(timeIntervalSince1970: 9_000 + TimeInterval(index * 60))
                )
            }
        }

        /// Puts a bottle feed authored by another caregiver into the child's
        /// zone, with the local CloudKit context already in place so a refresh
        /// pulls it rather than creating the zone. Returns the zone it used.
        @discardableResult
        func seedRemoteBottleFeed(
            child: Child,
            authoredBy authorID: UUID,
            occurredAt: Date
        ) async throws -> CKRecordZone.ID {
            let zoneID = CloudKitRecordNames.zoneID(for: child.id)
            try childRepository.saveCloudKitChildContext(
                CloudKitChildContext(
                    childID: child.id,
                    zoneID: zoneID,
                    databaseScope: .private
                )
            )
            try await client.modifyRecordZones(
                saving: [CKRecordZone(zoneID: zoneID)],
                deleting: [],
                databaseScope: .private
            )

            let event = try BottleFeedEvent(
                metadata: EventMetadata(
                    childID: child.id,
                    occurredAt: occurredAt,
                    createdAt: occurredAt,
                    createdBy: authorID,
                    updatedAt: occurredAt,
                    updatedBy: authorID
                ),
                amountMilliliters: 120
            )
            _ = try await client.modifyRecords(
                saving: [CloudKitRecordMapper.eventRecord(from: .bottleFeed(event), zoneID: zoneID)],
                deleting: [],
                databaseScope: .private,
                savePolicy: .changedKeys,
                atomically: true
            )

            return zoneID
        }
    }
}

// MARK: - CloudKitClientSpy

fileprivate actor CloudKitClientSpy: CloudKitClient {
    nonisolated let container: CKContainer? = CKContainer(identifier: "iCloud.com.adappt.BabyTracker.tests")

    private(set) var existingZoneIDs: Set<CKRecordZone.ID> = []
    private(set) var createdZoneIDs: [CKRecordZone.ID] = []
    private(set) var queriedZoneIDs: [CKRecordZone.ID] = []
    private(set) var zoneChangeZoneIDs: [CKRecordZone.ID] = []
    private(set) var zoneChangeRequests: [(zoneID: CKRecordZone.ID, databaseScope: CKDatabase.Scope, tokenWasNil: Bool)] = []
    private(set) var savedSubscriptionIDs: [String] = []
    private(set) var savedRecordBatches: [(databaseScope: CKDatabase.Scope, recordTypes: [String], savePolicy: CKModifyRecordsOperation.RecordSavePolicy)] = []
    private var databaseSubscriptionsByID: [String: CKSubscription] = [:]
    private var recordsByID: [CKRecord.ID: CKRecord] = [:]
    private var knownRecordTypesByZoneID: [CKRecordZone.ID: Set<String>] = [:]
    private var stallsAccountStatus = false
    private var expiresDatabaseChangeTokens = false
    private var modifyRecordsCallsBeforeStall: Int?
    private var zoneChangesCallsBeforeStall: Int?
    private var zoneChangesPageSize: Int?
    private var failsBottleFeedDownloads = false
    private var uploadInterruption: (@MainActor @Sendable () throws -> Void)?
    private(set) var databaseChangeTokenWasNil: [Bool] = []

    func accountStatus() async throws -> CKAccountStatus {
        if stallsAccountStatus {
            // Mirrors a CloudKit request stuck on the network: it only ends
            // when the calling task is cancelled.
            try await Task.sleep(for: .seconds(3600))
        }
        return .available
    }

    func setStallsAccountStatus(_ stalls: Bool) {
        stallsAccountStatus = stalls
    }

    func setExpiresDatabaseChangeTokens(_ expires: Bool) {
        expiresDatabaseChangeTokens = expires
    }

    func stallModifyRecords(afterCalls calls: Int) {
        modifyRecordsCallsBeforeStall = calls
    }

    func stallZoneChanges(afterCalls calls: Int?) {
        zoneChangesCallsBeforeStall = calls
    }

    /// Serves zone changes in pages, using the page's end offset as the token.
    func pageZoneChanges(pageSize: Int) {
        zoneChangesPageSize = pageSize
    }

    /// Reports bottle feeds as changed but undeliverable in zone changes.
    /// They can still be fetched by ID.
    func setFailsBottleFeedDownloads(_ fails: Bool) {
        failsBottleFeedDownloads = fails
    }

    /// Runs `action` while the next upload is in flight.
    func duringNextUpload(_ action: @escaping @MainActor @Sendable () throws -> Void) {
        uploadInterruption = action
    }

    func record(withID recordID: CKRecord.ID) -> CKRecord? {
        recordsByID[recordID]
    }

    /// Stores records as if another device had uploaded them.
    func seed(_ records: [CKRecord]) {
        for record in records {
            recordsByID[record.recordID] = record
        }
    }

    func resetZoneChangeRequests() {
        zoneChangeRequests = []
    }

    func userRecordID() async throws -> CKRecord.ID {
        CKRecord.ID(recordName: "test-user-record")
    }

    func recordZones(
        for ids: [CKRecordZone.ID],
        databaseScope: CKDatabase.Scope
    ) async throws -> [CKRecordZone.ID: CKRecordZone] {
        Dictionary(
            uniqueKeysWithValues: ids.compactMap { id in
                guard existingZoneIDs.contains(id) else {
                    return nil
                }

                return (id, CKRecordZone(zoneID: id))
            }
        )
    }

    func modifyRecordZones(
        saving zones: [CKRecordZone],
        deleting zoneIDs: [CKRecordZone.ID],
        databaseScope: CKDatabase.Scope
    ) async throws {
        for zone in zones {
            existingZoneIDs.insert(zone.zoneID)
            createdZoneIDs.append(zone.zoneID)
        }

        for zoneID in zoneIDs {
            existingZoneIDs.remove(zoneID)
        }
    }

    func records(
        for ids: [CKRecord.ID],
        databaseScope: CKDatabase.Scope
    ) async throws -> [CKRecord.ID: CKRecord] {
        Dictionary(
            uniqueKeysWithValues: ids.compactMap { id in
                guard let record = recordsByID[id] else {
                    return nil
                }

                return (id, record)
            }
        )
    }

    func records(
        matching query: CKQuery,
        in zoneID: CKRecordZone.ID,
        databaseScope: CKDatabase.Scope
    ) async throws -> [CKRecord] {
        queriedZoneIDs.append(zoneID)

        guard existingZoneIDs.contains(zoneID) else {
            throw CKError(.zoneNotFound)
        }

        guard knownRecordTypesByZoneID[zoneID, default: []].contains(query.recordType) else {
            throw CKError(
                .unknownItem,
                userInfo: [NSLocalizedDescriptionKey: "Did not find record type: \(query.recordType)"]
            )
        }

        return recordsByID.values.filter { record in
            record.recordType == query.recordType && record.recordID.zoneID == zoneID
        }
    }

    func modifyRecords(
        saving records: [CKRecord],
        deleting recordIDs: [CKRecord.ID],
        databaseScope: CKDatabase.Scope,
        savePolicy: CKModifyRecordsOperation.RecordSavePolicy,
        atomically: Bool
    ) async throws -> (
        saveResults: [CKRecord.ID: Result<CKRecord, Error>],
        deleteResults: [CKRecord.ID: Result<Void, Error>]
    ) {
        _ = atomically
        if let remainingCalls = modifyRecordsCallsBeforeStall {
            if remainingCalls == 0 {
                // Only ends when the calling task is cancelled.
                try await Task.sleep(for: .seconds(3600))
            }
            modifyRecordsCallsBeforeStall = remainingCalls - 1
        }
        if let interruption = uploadInterruption {
            uploadInterruption = nil
            try await interruption()
        }
        savedRecordBatches.append((
            databaseScope: databaseScope,
            recordTypes: records.map(\.recordType),
            savePolicy: savePolicy
        ))

        for record in records {
            recordsByID[record.recordID] = record
            knownRecordTypesByZoneID[record.recordID.zoneID, default: []].insert(record.recordType)
        }

        for recordID in recordIDs {
            recordsByID.removeValue(forKey: recordID)
        }

        return (
            saveResults: Dictionary(
                uniqueKeysWithValues: records.map { record in
                    (record.recordID, .success(record))
                }
            ),
            deleteResults: Dictionary(
                uniqueKeysWithValues: recordIDs.map { recordID in
                    (recordID, .success(()))
                }
            )
        )
    }

    func databaseChanges(
        in databaseScope: CKDatabase.Scope,
        since tokenData: Data?
    ) async throws -> CloudKitDatabaseChangeSet {
        databaseChangeTokenWasNil.append(tokenData == nil)
        if expiresDatabaseChangeTokens, tokenData != nil {
            throw CKError(.changeTokenExpired)
        }

        return CloudKitDatabaseChangeSet(
            modifiedZoneIDs: [],
            deletedZoneIDs: [],
            tokenData: nil,
            moreComing: false
        )
    }

    func recordZoneChanges(
        in zoneID: CKRecordZone.ID,
        databaseScope: CKDatabase.Scope,
        since tokenData: Data?
    ) async throws -> CloudKitRecordZoneChangeSet {
        zoneChangeZoneIDs.append(zoneID)
        zoneChangeRequests.append((
            zoneID: zoneID,
            databaseScope: databaseScope,
            tokenWasNil: tokenData == nil
        ))

        guard existingZoneIDs.contains(zoneID) else {
            throw CKError(.zoneNotFound)
        }

        if let remainingCalls = zoneChangesCallsBeforeStall {
            if remainingCalls == 0 {
                // Only ends when the calling task is cancelled.
                try await Task.sleep(for: .seconds(3600))
            }
            zoneChangesCallsBeforeStall = remainingCalls - 1
        }

        let changedRecords = recordsByID.values.filter { $0.recordID.zoneID == zoneID }
        let failedRecordIDs = failsBottleFeedDownloads
            ? changedRecords.filter { $0.recordType == CloudKitConfiguration.bottleFeedRecordType }.map(\.recordID)
            : []
        let zoneRecords = changedRecords.filter { !failedRecordIDs.contains($0.recordID) }

        guard let zoneChangesPageSize else {
            return CloudKitRecordZoneChangeSet(
                modifiedRecords: zoneRecords,
                failedRecordIDs: failedRecordIDs,
                deletions: [],
                tokenData: nil,
                moreComing: false
            )
        }

        let sortedRecords = zoneRecords.sorted { $0.recordID.recordName < $1.recordID.recordName }
        let pageStart = tokenData.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        let page = Array(sortedRecords.dropFirst(pageStart).prefix(zoneChangesPageSize))
        let pageEnd = pageStart + page.count

        return CloudKitRecordZoneChangeSet(
            modifiedRecords: page,
            deletions: [],
            tokenData: Data(String(pageEnd).utf8),
            moreComing: pageEnd < sortedRecords.count
        )
    }

    func accept(_ metadatas: [CKShare.Metadata]) async throws {}

    func subscription(
        withID subscriptionID: String,
        databaseScope: CKDatabase.Scope
    ) async throws -> CKSubscription? {
        _ = databaseScope
        return databaseSubscriptionsByID[subscriptionID]
    }

    func saveSubscription(
        _ subscription: CKSubscription,
        databaseScope: CKDatabase.Scope
    ) async throws {
        _ = databaseScope
        databaseSubscriptionsByID[subscription.subscriptionID] = subscription
        savedSubscriptionIDs.append(subscription.subscriptionID)
    }

    func resetSavedRecordBatches() {
        savedRecordBatches = []
    }
}
