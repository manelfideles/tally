import Foundation
import AppKit
import Combine

/// One alert the app wants the system to show.
struct PlannedNotification: Equatable {
    var id: String                  // "tally.reminder.<yyyy-MM-dd>.<reminder uuid>"
    var fireDate: Date              // for sorting and the "is it past" test
    var components: DateComponents  // year, month, day, hour, minute
    var title: String
    var body: String
}

/// Decides which alerts to schedule. Pure: it never touches the notification center,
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
}

/// The seam under the scheduler: what it needs from the system notification center, and nothing more.
/// It names no `UserNotifications` type. Every completion runs on the MAIN thread (the adapter hops there).
/// The real adapter is `SystemNotificationService`; the self-test uses a fake.
protocol NotificationService {
    /// Reads the permission. Contract: it only yields .notDetermined, .authorized or .denied.
    /// Never .unknown or .unbundled.
    func authorizationStatus(_ completion: @escaping (AlertStatus) -> Void)

    /// Shows the system permission prompt (alert + sound). `completion` runs after the user answered.
    /// It carries nothing: the caller re-reads the status.
    func requestAuthorization(_ completion: @escaping () -> Void)

    /// Identifiers of ALL pending requests (any prefix).
    func pendingIdentifiers(_ completion: @escaping ([String]) -> Void)

    /// Removes pending requests by id. Synchronous. Called even with `[]`.
    func removePending(identifiers: [String])

    /// Schedules one plan item: title, body, default sound, non-repeating calendar trigger.
    /// Fire and forget: the adapter reports add errors.
    func add(_ notification: PlannedNotification)
}

/// What the scheduler needs from the model. Three closures; nothing else.
struct ReminderInput {
    var plan: () -> [PlannedNotification]     // the alerts that should be pending now
    var anyReminderOn: () -> Bool             // is at least one reminder switched on
    var report: (AlertStatus) -> Void         // tells the model the permission changed
}

/// Decides when to ask for permission, when to clear pending alerts, when to skip an equal plan
/// and which call wins. It talks to the system only through a `NotificationService` and reads the
/// model only through a `ReminderInput`. It never exists in an unbundled binary: its owner checks `isBundled` first.
final class ReminderAlerts {
    static var isBundled: Bool { Bundle.main.bundleIdentifier != nil }
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!

    private let service: NotificationService
    private let input: ReminderInput
    private var cancellables = Set<AnyCancellable>()
    private var status: AlertStatus = .unknown
    private var lastScheduledPlan: [PlannedNotification]?
    private var forceNext = false
    private var generation = 0
    private var isRequesting = false
    private var didRequest = false

    init(service: NotificationService, input: ReminderInput) {
        self.service = service
        self.input = input
    }

    /// Wires the triggers (changes, day change, time zone, app active) and runs a first pass.
    /// This is the only place with Combine and `NSApplication`. The timing is not self-tested.
    func start(changes: AnyPublisher<Void, Never>) {
        let nc = NotificationCenter.default
        // `changes` fires before the change lands; the 1 s debounce lets the state settle.
        // Day or time zone changes force a reschedule: the plan can look equal while real fire times differ.
        Publishers.Merge3(
            changes.map { false },
            nc.publisher(for: .NSCalendarDayChanged).map { _ in true },
            nc.publisher(for: .NSSystemTimeZoneDidChange).map { _ in true })
            .handleEvents(receiveOutput: { [weak self] force in self?.noteTrigger(force: force) })
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.settle() }
            .store(in: &cancellables)
        nc.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshStatus() }
            .store(in: &cancellables)
        refreshStatus()
    }

    /// One trigger event, before the debounce. A forced event stays forced until `settle()`.
    func noteTrigger(force: Bool) {
        if force { forceNext = true }
    }

    /// The debounce fired: read and clear the sticky force flag, then run a pass.
    func settle() {
        let force = forceNext
        forceNext = false
        pass(force: force)
    }

    /// Re-reads the system permission, then runs a pass.
    func refreshStatus() {
        service.authorizationStatus { [weak self] new in
            guard let self else { return }
            if new != self.status {
                self.status = new
                self.lastScheduledPlan = nil
                self.input.report(new)
            }
            self.pass(force: false)
        }
    }

    static func openSystemSettings() { NSWorkspace.shared.open(settingsURL) }

    // MARK: pass

    /// Internal so the self-test can call it without Combine timing.
    func pass(force: Bool) {
        if status == .unknown { refreshStatus(); return }
        if status == .notDetermined && input.anyReminderOn() && !didRequest {
            requestPermission()
            return
        }
        guard status == .authorized else {
            // Not allowed: make sure nothing of ours stays pending. `[]` marks "already cleared".
            if force || lastScheduledPlan != [] { reschedule([]) }
            lastScheduledPlan = []
            return
        }
        let plan = input.plan()
        if !force && plan == lastScheduledPlan { return }
        lastScheduledPlan = plan
        reschedule(plan)
    }

    /// Asks once per launch, and only while a reminder is on.
    private func requestPermission() {
        guard !isRequesting else { return }
        isRequesting = true
        didRequest = true
        service.requestAuthorization { [weak self] in
            self?.isRequesting = false
            self?.refreshStatus()
        }
    }

    /// Removes every pending `tally.reminder.*` request, then adds the plan. A newer call cancels an older one.
    private func reschedule(_ plan: [PlannedNotification]) {
        generation += 1
        let gen = generation
        service.pendingIdentifiers { [weak self] ids in
            guard let self, gen == self.generation else { return }
            let stale = ids.filter { $0.hasPrefix(ReminderPlanner.idPrefix) }
            self.service.removePending(identifiers: stale)
            for n in plan { self.service.add(n) }
        }
    }
}
