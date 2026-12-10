import AlarmingCore
import SwiftUI

enum TimeText {
    static var uses24Hour: Bool {
        !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    static func minuteOfDay(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// A large time with a smaller AM or PM where the locale uses one.
    static func display(_ date: Date, size: CGFloat) -> AttributedString {
        var text = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).attributedStyle)
        text.font = .system(size: size, weight: .medium).monospacedDigit()
        for run in text.runs where run.dateField == .amPM {
            text[run.range].font = .system(size: size * 0.5, weight: .medium)
        }
        return text
    }

    static func ringsIn(_ date: Date, now: Date) -> String {
        let minutes = minutesUntil(date, now: now)
        guard minutes > 1 else { return "Rings in under a minute" }
        return "Rings in " + Duration.seconds(minutes * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated))
    }

    /// The time left alone, short enough to sit beside the app's name: "5h 52m".
    static func countdown(to date: Date, now: Date) -> String {
        let minutes = minutesUntil(date, now: now)
        // As in ringsIn, a single minute left still reads as under one.
        return DurationText.countdown(minutes: minutes > 1 ? minutes : 0)
    }

    /// Rounded up so an alarm at the next minute never reads as zero.
    private static func minutesUntil(_ date: Date, now: Date) -> Int {
        Int((date.timeIntervalSince(now) / 60).rounded(.up))
    }
}
