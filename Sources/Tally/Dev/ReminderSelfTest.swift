// DEV TOOL — selftest checks for reminders: the planner, the store plan, alert status, setup layout.
import AppKit
import SwiftUI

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
    }
}
