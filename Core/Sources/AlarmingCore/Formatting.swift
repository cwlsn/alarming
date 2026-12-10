import Foundation

public enum DurationText {
    /// "9m". Snoozes are whole minutes.
    public static func short(_ seconds: Int) -> String { "\(seconds / 60)m" }

    /// Time until a ring, as "5h 49m" or "1d 2h". Leading empty units are left out,
    /// and minutes are dropped once days are shown, so it stays short.
    public static func countdown(minutes: Int) -> String {
        guard minutes >= 1 else { return "<1m" }
        let (days, hours, rest) = (minutes / 1440, minutes % 1440 / 60, minutes % 60)
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return rest > 0 ? "\(hours)h \(rest)m" : "\(hours)h" }
        return "\(rest)m"
    }
}

extension SnoozePolicy {
    public var summary: String {
        guard isEnabled else { return "No snooze" }
        if let intervals, style != .constant || limit != nil {
            if style != .constant {
                let shown = intervals.prefix(4).map(DurationText.short).joined(separator: ", ")
                return intervals.count > 4 ? "Snooze \(shown)..." : "Snooze \(shown)"
            }
            return "Snooze \(firstMinutes)m, up to \(intervals.count)x"
        }
        return "Snooze \(firstMinutes)m, no limit"
    }
}
