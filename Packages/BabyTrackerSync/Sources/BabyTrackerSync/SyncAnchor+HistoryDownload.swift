import BabyTrackerPersistence

extension SyncAnchor {
    /// Whether every record type this version of the app can read was already
    /// supported when the token was saved.
    ///
    /// If not, the token has moved past the records the app skipped at the
    /// time, so the zone has to be downloaded from the start.
    var coversCurrentRecordTypes: Bool {
        recordTypesIdentifier == CloudKitConfiguration.syncedRecordTypesIdentifier
    }

    /// How many records have arrived so far while this zone's history is
    /// downloaded again. Nil when the zone has no such download to finish.
    var unfinishedHistoryDownloadRecordCount: Int? {
        coversCurrentRecordTypes ? historyDownloadRecordCount : 0
    }
}
