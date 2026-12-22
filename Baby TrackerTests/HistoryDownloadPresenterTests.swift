import BabyTrackerDomain
@testable import BabyTrackerFeature
import Testing

@MainActor
struct HistoryDownloadPresenterTests {
    private let halfway = HistoryDownloadProgress(recordCount: 100, remainingRecordCount: 50)

    @Test
    func aSyncDoesNotOpenTheScreen() {
        let presenter = HistoryDownloadPresenter()

        presenter.syncStarted()
        presenter.update(halfway)
        presenter.syncFinished(unfinishedProgress: halfway, isAccountUnavailable: false)

        #expect(presenter.state == nil)
    }

    @Test
    func aSkippedScreenStaysClosed() {
        let presenter = HistoryDownloadPresenter()
        presenter.show(halfway)
        presenter.syncStarted()

        presenter.skip()
        presenter.update(halfway)

        #expect(presenter.state == nil)
        #expect(presenter.shouldKeepScreenAwake == false)
    }

    @Test
    func anInterruptedSyncKeepsDownloadingWhenAnotherHasStarted() {
        let presenter = HistoryDownloadPresenter()
        presenter.show(halfway)
        presenter.syncStarted()
        presenter.syncStarted()

        presenter.syncFinished(unfinishedProgress: halfway, isAccountUnavailable: false)
        #expect(presenter.state?.phase == .downloading)

        presenter.syncFinished(unfinishedProgress: halfway, isAccountUnavailable: false)
        #expect(presenter.state?.phase == .stopped)
    }

    @Test
    func theScreenClosesWhenICloudIsUnavailable() {
        let presenter = HistoryDownloadPresenter()
        presenter.show(halfway)
        presenter.syncStarted()

        presenter.syncFinished(unfinishedProgress: halfway, isAccountUnavailable: true)

        #expect(presenter.state == nil)
    }

    @Test
    func progressNeverReadsAsFinished() {
        #expect(HistoryDownloadProgress(recordCount: 100, remainingRecordCount: 0).fractionCompleted == 0.99)
        #expect(HistoryDownloadProgress(recordCount: 0, remainingRecordCount: 0).fractionCompleted == 0)
    }
}
