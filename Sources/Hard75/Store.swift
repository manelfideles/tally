import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Model

/// Program presets. Add a case to add a preset; the Setup dropdown lists them all.
enum Preset: String, CaseIterable { case hard75 = "75 Hard challenge", custom = "Custom" }

enum HabitKind: String, CaseIterable { case check = "Checkbox", counter = "Counter", photo = "Photo" }

/// SI-first units offered in the Setup dropdown.
let unitChoices = ["L", "ml", "km", "m", "min", "h", "kg", "pages", "reps", "steps"]
let stepChoices: [Double] = [0.1, 0.25, 0.5, 1, 5, 10, 100, 500, 1000]

/// The definition of a habit (what to do). What you logged lives in `DayLog`.
struct Habit: Identifiable {
    var id = UUID()
    var title: String
    var detail: String = ""
    var kind: HabitKind = .check
    var goal: Double = 1
    var step: Double = 1
    var unit: String = ""
}

/// Everything logged on one challenge day.
struct DayLog {
    var progress: [UUID: Double] = [:]
    var photos: [UUID: NSImage] = [:]
    var mood: Int? = nil
}

/// A habit together with its log for one day — what the rows render.
struct HabitEntry: Identifiable {
    let habit: Habit
    var progress: Double
    var photo: NSImage?

    var id: UUID { habit.id }
    var isDone: Bool { habit.kind == .photo ? photo != nil : progress >= habit.goal - 0.0001 }
    var fraction: Double { habit.kind == .photo ? (photo == nil ? 0 : 1) : min(progress / max(habit.goal, 0.0001), 1) }
    var counterText: String { "\(fmt(progress)) / \(fmt(habit.goal)) \(habit.unit)" }
}

struct Reminder: Identifiable {
    var id = UUID()
    var time: Date
    var label: String
    var isOn = true
}

// MARK: - Store

/// In-memory for now. Persistence is the next step (see NOTES.md).
final class Store: ObservableObject {
    @Published var preset: Preset = .hard75
    @Published var hardHabits: [Habit]
    @Published var customHabits: [Habit]
    @Published var reminders: [Reminder]
    @Published var startDate: Date { didSet { selectedDay = today } }
    @Published var logs: [Int: DayLog] = [:]
    @Published var selectedDay: Int = 1
    @Published var showSetup = false
    @Published var celebration: (day: Int, at: Date)? = nil
    var frozenCelebration: Double? = nil   // snapshots only

    let totalDays = 75

    init() {
        startDate = Calendar.current.date(byAdding: .day, value: -22, to: Calendar.current.startOfDay(for: .now))!
        hardHabits = [
            Habit(title: "Workout 1", detail: "45 min"),
            Habit(title: "Workout 2", detail: "45 min, outdoors"),
            Habit(title: "Follow diet", detail: "No cheat meals, no alcohol"),
            Habit(title: "Water", kind: .counter, goal: 3.8, step: 0.5, unit: "L"),
            Habit(title: "Read", detail: "Non-fiction", kind: .counter, goal: 10, step: 1, unit: "pages"),
            Habit(title: "Progress photo", kind: .photo),
        ]
        customHabits = [
            Habit(title: "Meditate", detail: "10 min"),
            Habit(title: "Walk", kind: .counter, goal: 8, step: 1, unit: "km"),
            Habit(title: "Water", kind: .counter, goal: 2, step: 0.25, unit: "L"),
            Habit(title: "No sugar"),
            Habit(title: "Sleep by 23:00"),
        ]
        let cal = Calendar.current
        func at(_ h: Int, _ m: Int) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: .now)! }
        reminders = [
            Reminder(time: at(7, 0), label: "Morning workout"),
            Reminder(time: at(13, 0), label: "Water check"),
            Reminder(time: at(21, 0), label: "Close the day"),
        ]
        seedSampleHistory()
        selectedDay = today
    }

    /// Sample data: 22 past days, all done except two where a log was forgotten.
    private func seedSampleHistory() {
        let moods = [4, 3, 5, 4, 2, 1, 2, 4, 5, 3, 4, 2, 1, 3, 5, 3, 2, 4, 5, 4, 3, 2]
        let photo = NSImage(systemSymbolName: "person.crop.square.fill", accessibilityDescription: nil)!
        for d in 1...22 {
            var log = DayLog(mood: moods[d - 1])
            for h in hardHabits + customHabits {
                if h.kind == .photo { log.photos[h.id] = photo } else { log.progress[h.id] = h.goal }
            }
            logs[d] = log
        }
        logs[9]?.progress[hardHabits[3].id] = 3.0    // forgot the last half litre
        logs[17]?.progress[hardHabits[4].id] = 6     // forgot to log the last pages
        var t = DayLog(mood: 2)
        t.progress[hardHabits[0].id] = 1
        t.progress[hardHabits[2].id] = 1
        t.progress[hardHabits[3].id] = 2.5
        t.progress[hardHabits[4].id] = 4
        t.progress[customHabits[0].id] = 1
        logs[23] = t
    }

    // MARK: days

    var habits: [Habit] { preset == .hard75 ? hardHabits : customHabits }
    /// Today's challenge day number (1...75).
    var today: Int {
        let d = (Calendar.current.dateComponents([.day], from: startDate, to: Calendar.current.startOfDay(for: .now)).day ?? 0) + 1
        return max(1, min(totalDays, d))
    }
    var isViewingToday: Bool { selectedDay == today }
    func date(of day: Int) -> Date { Calendar.current.date(byAdding: .day, value: day - 1, to: startDate)! }
    var endDate: Date { date(of: totalDays) }

    func entries(_ day: Int) -> [HabitEntry] {
        let log = logs[day]
        return habits.map { HabitEntry(habit: $0, progress: log?.progress[$0.id] ?? 0, photo: log?.photos[$0.id]) }
    }
    var entries: [HabitEntry] { entries(selectedDay) }

    func isComplete(_ day: Int) -> Bool { let e = entries(day); return !e.isEmpty && e.allSatisfy(\.isDone) }
    func fraction(_ day: Int) -> Double { let e = entries(day); return e.isEmpty ? 0 : e.map(\.fraction).reduce(0, +) / Double(e.count) }
    func doneCount(_ day: Int) -> Int { entries(day).filter(\.isDone).count }
    func mood(_ day: Int) -> Int? { logs[day]?.mood }

    var completedDays: Int { (1...today).filter(isComplete).count }
    /// Past days with something not logged. A miss never resets the challenge; it stays open to fix.
    var openDays: [Int] { (1..<today).filter { !isComplete($0) } }
    var daysToGo: Int { totalDays - today + (isComplete(today) ? 0 : 1) }
    var streak: Int {
        var d = isComplete(today) ? today : today - 1
        var n = 0
        while d >= 1 && isComplete(d) { n += 1; d -= 1 }
        return n
    }
    var roughDays: Int { (1...today).filter { isComplete($0) && (mood($0) ?? 5) <= 2 }.count }

    func select(_ day: Int) { selectedDay = max(1, min(today, day)) }

    // MARK: logging (always on the selected day)

    func toggle(_ id: UUID) {
        guard let h = habits.first(where: { $0.id == id }) else { return }
        edit { log in
            let done = (log.progress[id] ?? 0) >= h.goal - 0.0001
            log.progress[id] = done ? 0 : h.goal
        }
    }
    func adjust(_ id: UUID, _ sign: Double) {
        guard let h = habits.first(where: { $0.id == id }) else { return }
        edit { log in log.progress[id] = max(0, min(h.goal, (log.progress[id] ?? 0) + sign * h.step)) }
    }
    func setMood(_ m: Int) { edit { $0.mood = m } }
    func clearPhoto(_ id: UUID) { edit { $0.photos[id] = nil } }

    func uploadPhoto(_ id: UUID) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) { edit { $0.photos[id] = img } }
    }

    /// Stub: the real build opens the Mac webcam (AVFoundation) in the popover.
    func capturePhoto(_ id: UUID) {
        edit { $0.photos[id] = NSImage(systemSymbolName: "person.crop.square.fill", accessibilityDescription: nil) }
    }

    private func edit(_ f: (inout DayLog) -> Void) {
        let day = selectedDay
        let wasComplete = isComplete(day)
        var log = logs[day] ?? DayLog()
        f(&log)
        logs[day] = log
        if !wasComplete && isComplete(day) { celebrate(day) }
    }

    func celebrate(_ day: Int? = nil) {
        let t = Date()
        celebration = (day ?? selectedDay, t)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.celebration?.at == t { self?.celebration = nil }
        }
    }

    // MARK: setup

    func addHabit() { customHabits.append(Habit(title: "New habit")) }
    func removeHabit(_ id: UUID) { customHabits.removeAll { $0.id == id } }
    func addReminder() { reminders.append(Reminder(time: Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!, label: "Reminder")) }
    func removeReminder(_ id: UUID) { reminders.removeAll { $0.id == id } }
    func shiftStart(_ days: Int) { startDate = Calendar.current.date(byAdding: .day, value: days, to: startDate)! }
    func shiftReminder(_ id: UUID, minutes: Int) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        reminders[i].time = Calendar.current.date(byAdding: .minute, value: minutes, to: reminders[i].time)!
    }
    var activeReminders: [Reminder] { reminders.filter(\.isOn).sorted { $0.time < $1.time } }
}

// MARK: - International formatting (SI units, 24 h clock, day-month dates)

private let gb = Locale(identifier: "en_GB")

func fmt(_ v: Double) -> String {
    if v == v.rounded() { return String(Int(v)) }
    return String(format: "%.2f", v).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
}

extension Date {
    var dayMonth: String { formatted(Date.FormatStyle(locale: gb).day().month(.abbreviated)) }
    var weekdayDayMonth: String { formatted(Date.FormatStyle(locale: gb).weekday(.abbreviated).day().month(.abbreviated)) }
    var hm: String { formatted(Date.FormatStyle(locale: gb).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}
