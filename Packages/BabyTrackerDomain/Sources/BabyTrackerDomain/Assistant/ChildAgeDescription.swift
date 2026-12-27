import Foundation

/// A child's age in words, so the birth date itself never has to be shared.
public enum ChildAgeDescription {
    public static func make(birthDate: Date, now: Date, calendar: Calendar) -> String? {
        let birthDay = calendar.startOfDay(for: birthDate)
        let today = calendar.startOfDay(for: now)
        guard birthDay <= today else { return nil }

        let age = calendar.dateComponents([.month, .day], from: birthDay, to: today)
        let months = age.month ?? 0
        let days = age.day ?? 0
        let dayText = "\(days) \(days == 1 ? "day" : "days")"

        guard months > 0 else { return dayText }
        let monthText = "\(months) \(months == 1 ? "month" : "months")"
        return days > 0 ? "\(monthText), \(dayText)" : monthText
    }
}
