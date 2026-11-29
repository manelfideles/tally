import Foundation
import UserNotifications

/// One alert the app wants the system to show.
struct PlannedNotification: Equatable {
    var id: String                  // "tally.reminder.<yyyy-MM-dd>.<reminder uuid>"
    var fireDate: Date              // for sorting and the "is it past" test
    var components: DateComponents  // year, month, day, hour, minute
    var title: String
    var body: String
}

/// Decides which alerts to schedule. Pure: it never touches `UNUserNotificationCenter`,
/// so the self-test can check it in an unbundled binary.
enum ReminderPlanner {
    static let idPrefix = "tally.reminder."
    static let windowDays = 7      // today + 6
    static let maxPending = 60     // the system limit is 64

    static func plan(reminders: [Reminder], now: Date, calendar: Calendar,
                     habitCount: Int, leftToday: [String], todayComplete: Bool,
                     lastDate: Date, days: Int = windowDays, cap: Int = maxPending) -> [PlannedNotification] {
        guard habitCount > 0 else { return [] }
        let active = reminders.filter(\.isOn)
        guard !active.isEmpty else { return [] }

        let start = calendar.startOfDay(for: now)
        let last = calendar.startOfDay(for: lastDate)
        var out: [(order: Int, n: PlannedNotification)] = []

        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start), day <= last else { continue }
            let isToday = offset == 0
            if isToday && todayComplete { continue }
            let body = isToday && !leftToday.isEmpty ? todayBody(left: leftToday) : futureBody(habitCount: habitCount)
            let key = dayKey(day, calendar)
            for r in active {
                guard let fire = calendar.date(bySettingHour: r.minutes / 60, minute: r.minutes % 60, second: 0, of: day),
                      fire > now else { continue }
                let label = r.label.trimmingCharacters(in: .whitespacesAndNewlines)
                out.append((out.count, PlannedNotification(
                    id: "\(idPrefix)\(key).\(r.id.uuidString)",
                    fireDate: fire,
                    components: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
                    title: label.isEmpty ? "Tally" : label,
                    body: body)))
            }
        }
        out.sort { $0.n.fireDate != $1.n.fireDate ? $0.n.fireDate < $1.n.fireDate : $0.order < $1.order }
        return out.prefix(cap).map(\.n)
    }

    /// "Left today: Water, Read" (at most 3 titles, then "+N more").
    static func todayBody(left: [String]) -> String {
        var parts = Array(left.prefix(3))
        if left.count > 3 { parts.append("+\(left.count - 3) more") }
        return "Left today: " + parts.joined(separator: ", ")
    }

    static func futureBody(habitCount: Int) -> String {
        habitCount == 1 ? "1 habit to log today." : "\(habitCount) habits to log today."
    }

    private static func dayKey(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

/// Whether Tally may show alerts.
enum AlertStatus: Equatable { case unknown, unbundled, notDetermined, authorized, denied }

extension AlertStatus {
    /// A binary without a bundle id (`make run`) can not use the notification center.
    static func initial(bundleIdentifier: String?) -> AlertStatus { bundleIdentifier == nil ? .unbundled : .unknown }

    static func from(_ s: UNAuthorizationStatus) -> AlertStatus {
        switch s {
        case .authorized, .provisional: return .authorized
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        default: return .notDetermined
        }
    }
}
