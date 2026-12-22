import Foundation

/// How far the app has got with downloading history again that is already on
/// this device.
///
/// CloudKit doesn't say how many records a download holds, so this is an
/// estimate based on how many the device already knew about.
public struct HistoryDownloadProgress: Equatable, Sendable {
    public let recordCount: Int
    public let remainingRecordCount: Int

    public init(recordCount: Int, remainingRecordCount: Int) {
        self.recordCount = recordCount
        self.remainingRecordCount = remainingRecordCount
    }

    /// Stops short of 1, because the download can hold more records than the
    /// device knew about and this value only exists while it is unfinished.
    public var fractionCompleted: Double {
        guard recordCount > 0 else {
            return 0
        }

        let fraction = 1 - Double(remainingRecordCount) / Double(recordCount)
        return min(max(fraction, 0), 0.99)
    }
}
