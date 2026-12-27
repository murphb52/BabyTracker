import BabyTrackerDomain
import Foundation

/// "Based on 4 entries for bottle feeds, 1 – 7 Nov". It describes what was
/// looked up, so a wrong date range is easy to spot.
public enum AssistantEvidenceText {
    public static func line(for evidence: AssistantEvidence, calendar: Calendar) -> String {
        let count = evidence.matchCount == 1 ? "1 entry" : "\(evidence.matchCount) entries"
        return "Based on \(count) for \(AssistantKindText.list(evidence.kinds)), \(dates(evidence.range, calendar))"
    }

    private static func dates(_ range: EventDateRange?, _ calendar: Calendar) -> String {
        guard let range,
              let lastDay = calendar.date(byAdding: .day, value: -1, to: range.end) else {
            return "all time"
        }
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        let first = range.start.formatted(style)
        let last = lastDay.formatted(style)
        return first == last ? first : "\(first) – \(last)"
    }
}
