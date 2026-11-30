// DEV TOOL — selftest checks for reminders: the planner, the store plan, alert status, setup layout.
import AppKit
import SwiftUI
import UserNotifications   // value types only; the center itself is never named here

/// A fake notification center. It never returns `.unknown` or `.unbundled` (a synchronous fake that did
/// would recurse forever through the "status unknown, read it first" rule, as the real contract forbids it).
private final class FakeNotificationService: NotificationService {
    var status: AlertStatus                  // what the next status read returns
    var statusAfterRequest: AlertStatus?     // applied when the permission prompt "is answered"
    var pending: [String] = []               // ids the "center" holds (foreign ids allowed)
    var manual = false                       // true: hold completions until step() or flush()
    private(set) var statusReads = 0, authRequests = 0
    private(set) var removed: [[String]] = []    // one entry per removePending call, even an empty one
    private(set) var added: [PlannedNotification] = []
    private var held: [() -> Void] = []

    init(_ s: AlertStatus) { status = s }

    private func deliver(_ f: @escaping () -> Void) { if manual { held.append(f) } else { f() } }

    func authorizationStatus(_ completion: @escaping (AlertStatus) -> Void) {
        statusReads += 1
        let s = status
        deliver { completion(s) }
    }
    func requestAuthorization(_ completion: @escaping () -> Void) {
        authRequests += 1
        guard authRequests <= 5 else { return }   // a broken scheduler would loop here; stop it so a check fails, not a crash
        deliver { [self] in
            if let s = statusAfterRequest { status = s }
            completion()
        }
    }
    func pendingIdentifiers(_ completion: @escaping ([String]) -> Void) {
        let ids = pending                    // snapshot at call time, like the system
        deliver { completion(ids) }
    }
    func removePending(identifiers: [String]) {
        removed.append(identifiers)
        pending.removeAll { identifiers.contains($0) }
    }
    func add(_ notification: PlannedNotification) {
        added.append(notification)
        pending.append(notification.id)
    }

    /// Runs the OLDEST held completion only.
    func step() { if !held.isEmpty { held.removeFirst()() } }
    /// Runs held completions until none are left (also those queued while flushing).
    func flush() { while !held.isEmpty { step() } }
}

/// A scheduler wired to the fake, with a plan and a "reminder on" flag the test can change.
private final class SchedulerHarness {
    let service: FakeNotificationService
    var plan: [PlannedNotification] = []
    var anyOn = false
    var reports: [AlertStatus] = []
    lazy var alerts = ReminderAlerts(
        service: service,
        input: ReminderInput(plan: { [unowned self] in self.plan },
                             anyReminderOn: { [unowned self] in self.anyOn },
                             report: { [unowned self] in self.reports.append($0) }))

    init(_ status: AlertStatus) { service = FakeNotificationService(status) }
}

/// A plan item with a fixed date. `name` becomes the end of the id.
private func pn(_ name: String, hour: Int) -> PlannedNotification {
    PlannedNotification(id: "\(ReminderPlanner.idPrefix)2026-11-29.\(name)",
                        fireDate: Date(timeIntervalSince1970: Double(hour) * 3600),
                        components: DateComponents(year: 2026, month: 11, day: 29, hour: hour, minute: 0),
                        title: "Title \(name)", body: "Body \(name)")
}

@MainActor
enum ReminderSelfTest {
    static func run(_ check: (Bool, String) -> Void) {
        let big = SelfTest.bigImage()

        // 1. Reminder notifications (pure planner; the notification center is never touched here).
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
            utc.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))!
        }
        func rem(_ h: Int, _ m: Int = 0, _ label: String, on: Bool = true) -> Reminder {
            var r = Reminder(minutes: h * 60 + m, label: label); r.isOn = on; return r
        }
        func dayOf(_ n: PlannedNotification) -> String { String(format: "%04d-%02d-%02d", n.components.year!, n.components.month!, n.components.day!) }
        let now0 = at(2026, 11, 29, 10)
        let far = utc.date(byAdding: .day, value: 75, to: now0)!
        let r1 = rem(7, 0, "Morning"), r2 = rem(13, 0, "Water check"), r3 = rem(18, 0, "Muted", on: false)
        func plan(_ rs: [Reminder], now: Date = now0, habits: Int = 6, left: [String] = ["Water", "Read"],
                  complete: Bool = false, last: Date = far) -> [PlannedNotification] {
            ReminderPlanner.plan(reminders: rs, now: now, calendar: utc, habitCount: habits,
                                 leftToday: left, todayComplete: complete, lastDate: last)
        }
        let p = plan([r1, r2, r3])
        check(p.count == 13, "reminder plan: 1 today + 6 future days for 2 active reminders")
        let future = p.filter { dayOf($0) != "2026-11-29" }
        check(future.count == 12 && future.allSatisfy { ($0.components.hour!, $0.components.minute!) == (7, 0) || ($0.components.hour!, $0.components.minute!) == (13, 0) }
              && Set(future.map(dayOf)).count == 6, "reminder plan: every future day has each reminder at its HH:MM")
        check(!p.contains { $0.title == "Muted" }, "reminder plan: muted reminder never scheduled")
        check(!p.contains { dayOf($0) == "2026-11-29" && $0.components.hour == 7 }, "reminder plan: past time today is skipped")
        check(plan([rem(10, 0, "Now")]).allSatisfy { dayOf($0) != "2026-11-29" }, "reminder plan: a time equal to now is skipped")
        let done = plan([r1, r2, r3], complete: true)
        check(!done.contains { dayOf($0) == "2026-11-29" } && done.count == 12, "reminder plan: nothing today when today is complete")
        check(p.first { $0.title == "Water check" && dayOf($0) == "2026-11-29" }?.body == "Left today: Water, Read", "reminder plan: today body lists what is left")
        check(ReminderPlanner.todayBody(left: ["A", "B", "C"]) == "Left today: A, B, C"
              && ReminderPlanner.todayBody(left: ["A", "B", "C", "D"]) == "Left today: A, B, C, +1 more"
              && ReminderPlanner.todayBody(left: ["A", "B", "C", "D", "E"]) == "Left today: A, B, C, +2 more", "reminder plan: body shows at most 3 titles")
        check(p.first { dayOf($0) == "2026-11-30" }?.body == "6 habits to log today."
              && plan([r1], habits: 1).first { dayOf($0) == "2026-11-30" }?.body == "1 habit to log today.", "reminder plan: future body counts habits")
        check(p.first { $0.title == "Water check" } != nil && plan([rem(13, 0, "  ")]).first?.title == "Tally", "reminder plan: title is the label, blank label falls back")
        check(p.allSatisfy { $0.id.hasPrefix(ReminderPlanner.idPrefix) } && Set(p.map(\.id)).count == p.count, "reminder plan: ids are unique and prefixed")
        let many = (8...17).map { rem($0, 0, "R\($0)") }
        let capped = plan(many, now: at(2026, 11, 29, 7))
        check(capped.count == 60 && capped.map(\.fireDate) == capped.map(\.fireDate).sorted() && dayOf(capped[0]) == "2026-11-29", "reminder plan: capped at 60, earliest kept")
        check(plan([r1, r2], last: utc.date(byAdding: .day, value: 1, to: now0)!).count == 3, "reminder plan: stops after the challenge end date")
        check(plan([r1, r2], habits: 0).isEmpty && plan([]).isEmpty, "reminder plan: no habits or no reminders gives no alerts")
        let late = plan([rem(23, 55, "Late"), rem(0, 0, "Early")], now: at(2026, 11, 29, 23, 50))
        check(late.filter { dayOf($0) == "2026-11-29" }.count == 1 && late.filter { dayOf($0) == "2026-11-30" }.count == 2, "reminder plan: crosses midnight")

        // 2. Store-level plan (live calendar; `now` is 00:01 today so 12:00 and 15:00 are always ahead).
        let s = Store(persistence: MemoryPersistence())
        s.preset = .custom
        let cal = Calendar.current
        let soon = cal.startOfDay(for: .now).addingTimeInterval(60)
        let ra = rem(12, 0, "Noon"), rb = rem(15, 0, "Three")
        s.reminders = [ra, rb]
        func count(_ id: UUID, _ ps: [PlannedNotification]) -> Int { ps.filter { $0.id.hasSuffix(id.uuidString) }.count }
        let before = s.reminderPlan(now: soon)
        s.reminders[0].isOn = false
        let muted = s.reminderPlan(now: soon)
        check(count(ra.id, before) == 7 && count(rb.id, before) == 7 && count(ra.id, muted) == 0 && count(rb.id, muted) == 7, "store plan: muting a reminder drops its alerts")
        s.reminders[0].isOn = true
        s.removeReminder(ra.id)
        let deleted = s.reminderPlan(now: soon)
        check(count(ra.id, deleted) == 0 && count(rb.id, deleted) == 7, "store plan: deleting a reminder drops its alerts")
        s.shiftReminder(rb.id, minutes: 15)
        let moved = s.reminderPlan(now: soon)
        check(moved.count == 7 && moved.allSatisfy { $0.components.hour == 15 && $0.components.minute == 15 }, "store plan: editing a reminder time moves its alerts")
        s.select(s.today)
        let first = s.habits[0]
        let todayKey = cal.dateComponents([.year, .month, .day], from: .now)
        func isToday(_ n: PlannedNotification) -> Bool { n.components.year == todayKey.year && n.components.month == todayKey.month && n.components.day == todayKey.day }
        let b1 = s.reminderPlan(now: soon).first(where: isToday)?.body ?? ""
        s.toggle(first.id)
        let b2 = s.reminderPlan(now: soon).first(where: isToday)?.body ?? ""
        check(b1.contains(first.title) && !b2.contains(first.title) && b2.hasPrefix("Left today:"), "store plan: logging a habit updates today's text")
        for h in s.habits where !s.entries(s.today).first(where: { $0.id == h.id })!.isDone {
            h.kind == .photo ? s.setPhoto(h.id, big) : s.adjust(h.id, 1000)
        }
        let full = s.reminderPlan(now: soon)
        check(s.isComplete(s.today) && !full.contains(where: isToday) && full.count == 6, "store plan: a complete day schedules nothing today")
        // 3. Alert status, reminder pipeline.
        check(AlertStatus.initial(bundleIdentifier: nil) == .unbundled && AlertStatus.initial(bundleIdentifier: "x") == .unknown, "alert status: unbundled run is detected")
        check(AlertStatus.from(.authorized) == .authorized && AlertStatus.from(.denied) == .denied
              && AlertStatus.from(.notDetermined) == .notDetermined && AlertStatus.from(.provisional) == .authorized, "alert status: system status maps")

        let u = Store(persistence: MemoryPersistence())
        u.startReminders()
        check(!ReminderAlerts.isBundled && u.alertStatus == .unbundled, "reminder pipeline: startReminders is a no-op unbundled")

        // 4. Setup layout. Setup must never scroll: measure its rendered height in each alert state, light and dark.
        func setupHeight(_ status: AlertStatus, _ scheme: ColorScheme) -> Int {
            let st = Store(persistence: MemoryPersistence())
            st.preset = .custom
            st.alertStatus = status
            let r = ImageRenderer(content: SetupView(theme: .graphite(scheme)).environmentObject(st)
                .environment(\.staticRender, true).environment(\.colorScheme, scheme))
            r.scale = 1
            return r.cgImage?.height ?? 0
        }
        var hs: [AlertStatus: [Int]] = [:]
        for st in [AlertStatus.authorized, .denied, .unbundled, .notDetermined, .unknown] { hs[st] = [setupHeight(st, .light), setupHeight(st, .dark)] }
        let worst = hs.values.flatMap { $0 }.max() ?? 0
        let summary = "(authorized \(hs[.authorized]!), denied \(hs[.denied]!), unbundled \(hs[.unbundled]!))"
        check(worst > 0 && worst <= 720, "setup layout: alert hints fit in <= 720 pt \(summary)")
        check(hs[.denied]!.indices.allSatisfy { hs[.denied]![$0] - hs[.authorized]![$0] <= 56 }
              && hs[.unbundled]!.indices.allSatisfy { hs[.unbundled]![$0] - hs[.authorized]![$0] <= 56 }, "setup layout: hint adds at most 56 pt")
        check(hs[.authorized] == hs[.notDetermined] && hs[.authorized] == hs[.unknown], "setup layout: no hint when authorized or undetermined")

        // 5. Reminder scheduler (fake service). The real center is never touched; the seam is `NotificationService`.
        let planA = [pn("A", hour: 7), pn("B", hour: 13)]
        do {   // permission
            let h = SchedulerHarness(.notDetermined)
            h.anyOn = true
            h.alerts.refreshStatus()
            check(h.service.authRequests == 1, "reminder scheduler: asks permission once while a reminder is on and status is notDetermined")
            h.alerts.refreshStatus(); h.alerts.refreshStatus(); h.alerts.pass(force: false)
            check(h.service.authRequests == 1, "reminder scheduler: never asks twice in one launch")
        }
        do {
            let h = SchedulerHarness(.notDetermined)
            h.anyOn = false
            h.alerts.refreshStatus()
            check(h.service.authRequests == 0, "reminder scheduler: no permission request when no reminder is on")
        }
        do {
            var asked = 0
            for st in [AlertStatus.denied, .authorized] {
                let h = SchedulerHarness(st)
                h.anyOn = true
                h.alerts.refreshStatus()
                asked += h.service.authRequests
            }
            check(asked == 0, "reminder scheduler: no permission request when status is already decided")
        }
        do {
            let h = SchedulerHarness(.notDetermined)
            h.anyOn = true
            h.plan = planA
            h.service.statusAfterRequest = .authorized
            h.alerts.refreshStatus()
            check(h.service.statusReads == 2 && h.reports == [.notDetermined, .authorized] && h.service.added == planA,
                  "reminder scheduler: status is read again after the permission result")
        }
        do {
            let h = SchedulerHarness(.authorized)
            h.service.manual = true
            h.plan = planA
            h.alerts.pass(force: false)
            let waiting = h.service.statusReads == 1 && h.service.removed.isEmpty && h.service.added.isEmpty
            h.service.flush()
            check(waiting && h.service.added == planA, "reminder scheduler: a pass before the status is known reads it first")
        }
        do {   // status sink
            let h = SchedulerHarness(.denied)
            h.alerts.refreshStatus()
            h.alerts.refreshStatus()
            let once = h.reports == [.denied]
            h.service.status = .authorized
            h.alerts.refreshStatus()
            check(once && h.reports == [.denied, .authorized], "reminder scheduler: status is reported on change only")
        }
        do {   // clearing when not allowed
            let h = SchedulerHarness(.denied)
            h.service.pending = ["tally.reminder.old", "com.other.x"]
            h.alerts.refreshStatus()
            check(h.service.removed == [["tally.reminder.old"]], "reminder scheduler: denied clears pending tally.reminder ids once")
            h.alerts.pass(force: false)
            h.alerts.refreshStatus()
            check(h.service.removed.count == 1 && h.service.added.isEmpty, "reminder scheduler: denied does not clear again on later passes")
            h.alerts.pass(force: true)
            check(h.service.removed.count == 2, "reminder scheduler: force clears again when denied")
        }
        do {
            let h = SchedulerHarness(.notDetermined)
            h.anyOn = false
            h.alerts.refreshStatus()
            h.alerts.pass(force: false)
            h.alerts.refreshStatus()
            check(h.service.removed.count == 1 && h.service.authRequests == 0, "reminder scheduler: notDetermined with no reminder on also clears once")
        }
        let planB = [pn("C", hour: 9)]
        do {   // scheduling
            let h = SchedulerHarness(.authorized)
            h.plan = planA
            h.service.pending = ["tally.reminder.stale", planA[0].id]
            h.alerts.refreshStatus()
            check(h.service.added == planA && h.service.removed == [["tally.reminder.stale", planA[0].id]]
                  && h.service.pending == planA.map(\.id),
                  "reminder scheduler: an authorized pass removes stale ids, then adds the plan in order")
            let planA2 = [pn("A", hour: 7), pn("B", hour: 13)]   // equal to planA, built again: value equality, not identity
            h.plan = planA2
            h.alerts.pass(force: false)
            check(h.service.removed.count == 1 && h.service.added.count == planA.count, "reminder scheduler: an equal plan is not rescheduled")
            h.alerts.pass(force: true)
            check(h.service.removed.count == 2 && h.service.added.count == 2 * planA.count, "reminder scheduler: force reschedules an equal plan")
            h.plan = planB
            h.alerts.pass(force: false)
            check(h.service.removed.count == 3 && h.service.added.count == 2 * planA.count + 1 && h.service.added.last == planB[0],
                  "reminder scheduler: a different plan is rescheduled")
        }
        do {
            let h = SchedulerHarness(.authorized)
            h.plan = planA
            h.alerts.refreshStatus()
            h.service.status = .denied
            h.alerts.refreshStatus()
            h.service.status = .authorized
            h.alerts.refreshStatus()
            // Same for an empty plan: granted while no reminder is on, the first allowed pass still clears stale ids.
            let e = SchedulerHarness(.notDetermined)
            e.alerts.refreshStatus()
            e.service.status = .authorized
            e.alerts.refreshStatus()
            check(h.service.added == planA + planA && e.service.removed.count == 2, "reminder scheduler: a status change forgets the last plan")
        }
        do {
            let h = SchedulerHarness(.authorized)
            h.service.pending = ["tally.reminder.2026-11-28.U", "com.other.1", "tally.reminders.x"]
            h.alerts.refreshStatus()
            check(h.service.removed == [["tally.reminder.2026-11-28.U"]] && h.service.pending == ["com.other.1", "tally.reminders.x"],
                  "reminder scheduler: only tally.reminder. ids are removed")
        }
        do {   // newest call wins
            let h = SchedulerHarness(.authorized)
            h.service.manual = true
            h.plan = planA
            h.alerts.refreshStatus()
            h.service.step()                    // status delivered: the plan pass asks for the pending ids (read #1, held)
            h.plan = planB
            h.alerts.pass(force: true)          // read #2, held
            h.service.flush()
            check(h.service.added == planB && h.service.removed.count == 1, "reminder scheduler: a newer pass cancels an older one")
        }
        do {   // triggers (no Combine: noteTrigger is one event, settle is the debounce firing)
            let h = SchedulerHarness(.authorized)
            h.plan = planA
            h.alerts.refreshStatus()
            var (r, a) = (h.service.removed.count, h.service.added.count)
            func unchanged() -> Bool { h.service.removed.count == r && h.service.added.count == a }
            func forced() -> Bool { h.service.removed.count == r + 1 && h.service.added.count == a + planA.count }
            func remember() { (r, a) = (h.service.removed.count, h.service.added.count) }
            h.alerts.noteTrigger(force: false); h.alerts.settle()
            check(unchanged(), "reminder scheduler: a change trigger without force leaves an equal plan alone")
            h.alerts.noteTrigger(force: true); h.alerts.settle()
            check(forced(), "reminder scheduler: a day or time zone trigger forces an equal plan")
            remember()
            h.alerts.noteTrigger(force: true); h.alerts.noteTrigger(force: false); h.alerts.settle()
            check(forced(), "reminder scheduler: force survives a later plain trigger in the same window")
            remember()
            h.alerts.settle()
            check(unchanged(), "reminder scheduler: force is consumed by one settle")
        }
        do {   // request mapping (pure: builds a request without the center, so it runs unbundled) and the unbundled no-op
            let n = pn("A", hour: 7)
            let req = SystemNotificationService.makeRequest(n)
            check(req.identifier == n.id && req.content.title == n.title && req.content.body == n.body,
                  "reminder request: identifier, title and body come from the plan item")
            check(req.content.sound == .default, "reminder request: default sound")
            let trigger = req.trigger as? UNCalendarNotificationTrigger
            check(trigger != nil && trigger?.repeats == false && trigger?.dateComponents == n.components,
                  "reminder request: non-repeating calendar trigger with the plan's date components")
            u.refreshAlertStatus()
            check(u.alertStatus == .unbundled, "reminder pipeline: refreshAlertStatus is a no-op unbundled")
        }
    }
}
