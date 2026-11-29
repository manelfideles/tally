import Foundation
import AppKit
import Combine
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

/// The only place that calls `UNUserNotificationCenter`. Every entry point checks `isBundled` first:
/// the center raises an exception in an unbundled binary (`make run`).
final class ReminderAlerts {
    static var isBundled: Bool { Bundle.main.bundleIdentifier != nil }
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!

    private weak var store: Store?
    private var cancellables = Set<AnyCancellable>()
    private var status: AlertStatus = .unknown
    private var lastScheduledPlan: [PlannedNotification]?
    private var forceNext = false
    private var generation = 0
    private var isRequesting = false
    private var didRequest = false

    /// Reads the permission, wires the triggers (changes, day change, time zone, app active) and runs a first pass.
    func start(store: Store) {
        guard Self.isBundled else { return }
        self.store = store
        let nc = NotificationCenter.default
        // `objectWillChange` fires before the change lands; the 1 s debounce lets the state settle.
        // Day or time zone changes force a reschedule: the plan can look equal while real fire times differ.
        Publishers.Merge3(
            store.objectWillChange.map { false },
            nc.publisher(for: .NSCalendarDayChanged).map { _ in true },
            nc.publisher(for: .NSSystemTimeZoneDidChange).map { _ in true })
            .handleEvents(receiveOutput: { [weak self] force in if force { self?.forceNext = true } })
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let force = self.forceNext
                self.forceNext = false
                self.pass(force: force)
            }
            .store(in: &cancellables)
        nc.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshStatus() }
            .store(in: &cancellables)
        refreshStatus()
    }

    /// Re-reads the system permission, then runs a pass.
    func refreshStatus() {
        guard Self.isBundled else { return }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let new = AlertStatus.from(settings.authorizationStatus)
            DispatchQueue.main.async {
                guard let self else { return }
                if new != self.status { self.status = new; self.lastScheduledPlan = nil }
                if self.store?.alertStatus != new { self.store?.alertStatus = new }
                self.pass(force: false)
            }
        }
    }

    static func openSystemSettings() { NSWorkspace.shared.open(settingsURL) }

    // MARK: pass

    private func pass(force: Bool) {
        guard Self.isBundled, let store else { return }
        if status == .unknown { refreshStatus(); return }
        if status == .notDetermined && !store.activeReminders.isEmpty && !didRequest {
            requestPermission()
            return
        }
        guard status == .authorized else {
            // Not allowed: make sure nothing of ours stays pending. `[]` marks "already cleared".
            if force || lastScheduledPlan != [] { reschedule([]) }
            lastScheduledPlan = []
            return
        }
        let plan = store.reminderPlan()
        if !force && plan == lastScheduledPlan { return }
        lastScheduledPlan = plan
        reschedule(plan)
    }

    /// Asks once per launch, and only while a reminder is on.
    private func requestPermission() {
        guard !isRequesting else { return }
        isRequesting = true
        didRequest = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.isRequesting = false
                self?.refreshStatus()
            }
        }
    }

    /// Removes every pending `tally.reminder.*` request, then adds the plan. A newer call cancels an older one.
    private func reschedule(_ plan: [PlannedNotification]) {
        generation += 1
        let gen = generation
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { [weak self] pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(ReminderPlanner.idPrefix) }
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                center.removePendingNotificationRequests(withIdentifiers: stale)
                for n in plan {
                    let content = UNMutableNotificationContent()
                    content.title = n.title
                    content.body = n.body
                    content.sound = .default
                    let trigger = UNCalendarNotificationTrigger(dateMatching: n.components, repeats: false)
                    center.add(UNNotificationRequest(identifier: n.id, content: content, trigger: trigger)) { error in
                        if let error { print("tally: could not schedule \(n.id): \(error.localizedDescription)") }
                    }
                }
            }
        }
    }
}
