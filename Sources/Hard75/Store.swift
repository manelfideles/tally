import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Program presets. Add a case to add a preset; the Setup dropdown lists them all.
enum Preset: String, CaseIterable { case hard75 = "75 Hard challenge", custom = "Custom" }

enum HabitKind: String, CaseIterable { case check = "Checkbox", counter = "Counter", photo = "Photo" }

/// SI-first units offered in the Setup dropdown.
let unitChoices = ["L", "ml", "km", "m", "min", "h", "kg", "pages", "reps", "steps"]
let stepChoices: [Double] = [0.1, 0.25, 0.5, 1, 5, 10, 100, 500, 1000]

/// One daily habit. A checkbox has goal 1. A counter adds `step` per tap. A photo is done when a photo exists.
struct Habit: Identifiable {
    var id = UUID()
    var title: String
    var detail: String = ""
    var kind: HabitKind = .check
    var goal: Double = 1
    var step: Double = 1
    var unit: String = ""
    var progress: Double = 0
    var photo: NSImage? = nil

    var isDone: Bool { kind == .photo ? photo != nil : progress >= goal - 0.0001 }
    var fraction: Double { kind == .photo ? (photo == nil ? 0 : 1) : min(progress / max(goal, 0.0001), 1) }
    var counterText: String { "\(fmt(progress)) / \(fmt(goal)) \(unit)" }
}

struct Reminder: Identifiable {
    var id = UUID()
    var time: Date
    var label: String
    var isOn = true
}

struct PastDay { var complete: Bool; var mood: Int? }

/// In-memory state only for the prototype. The real app keeps everything local
/// (JSON + photos in ~/Library/Application Support/Hard75). No network, no account.
final class Store: ObservableObject {
    static let variants = ["G", "H", "I"]
    static let names = ["G": "Graphite", "H": "Paper", "I": "Mono"]

    @Published var variant: String
    @Published var preset: Preset = .hard75
    @Published var hardHabits: [Habit]
    @Published var customHabits: [Habit]
    @Published var reminders: [Reminder]
    @Published var startDate: Date
    @Published var mood: Int? = 2
    @Published var celebrateAt: Date? = nil
    @Published var showSetup = false
    var frozenCelebration: Double? = nil   // snapshots only

    let totalDays = 75
    let history: [PastDay]

    init(variant: String) {
        self.variant = Store.variants.contains(variant) ? variant : "G"
        startDate = Calendar.current.date(byAdding: .day, value: -22, to: Calendar.current.startOfDay(for: .now))!
        hardHabits = [
            Habit(title: "Workout 1", detail: "45 min", progress: 1),
            Habit(title: "Workout 2", detail: "45 min, outdoors"),
            Habit(title: "Follow diet", detail: "No cheat meals, no alcohol", progress: 1),
            Habit(title: "Water", kind: .counter, goal: 3.8, step: 0.5, unit: "L", progress: 2.5),
            Habit(title: "Read", detail: "Non-fiction", kind: .counter, goal: 10, step: 1, unit: "pages", progress: 4),
            Habit(title: "Progress photo", kind: .photo),
        ]
        customHabits = [
            Habit(title: "Meditate", detail: "10 min", progress: 1),
            Habit(title: "Walk", kind: .counter, goal: 8, step: 1, unit: "km", progress: 5),
            Habit(title: "Water", kind: .counter, goal: 2, step: 0.25, unit: "L", progress: 1.25),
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
        // Mixed moods on purpose: the grid shows the hard days you still finished.
        let moods = [4, 3, 5, 4, 2, 1, 2, 4, 5, 3, 4, 2, 1, 3, 5, 3, 2, 4, 5, 4, 3, 2]
        history = moods.map { PastDay(complete: true, mood: $0) }
    }

    // MARK: derived

    var habits: [Habit] { preset == .hard75 ? hardHabits : customHabits }
    var day: Int { (Calendar.current.dateComponents([.day], from: startDate, to: Calendar.current.startOfDay(for: .now)).day ?? 0) + 1 }
    var doneCount: Int { habits.filter(\.isDone).count }
    var allDone: Bool { !habits.isEmpty && doneCount == habits.count }
    var todayFraction: Double { habits.isEmpty ? 0 : habits.map(\.fraction).reduce(0, +) / Double(habits.count) }
    var completedDays: Int { history.filter(\.complete).count + (allDone ? 1 : 0) }
    var daysToGo: Int { totalDays - completedDays }
    var streak: Int { history.reversed().prefix { $0.complete }.count + (allDone ? 1 : 0) }
    var endDate: Date { Calendar.current.date(byAdding: .day, value: totalDays - 1, to: startDate)! }
    var activeReminders: [Reminder] { reminders.filter(\.isOn).sorted { $0.time < $1.time } }
    var nextReminder: Reminder? {
        let now = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let mins = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        return activeReminders.first { r in
            let c = Calendar.current.dateComponents([.hour, .minute], from: r.time)
            return (c.hour ?? 0) * 60 + (c.minute ?? 0) > mins
        } ?? activeReminders.first
    }
    var roughDays: Int { history.filter { ($0.mood ?? 5) <= 2 }.count }
    func moodFor(day n: Int) -> Int? { n == day ? mood : (n <= history.count ? history[n - 1].mood : nil) }

    // MARK: habit actions

    func toggle(_ id: UUID) { mutate(id) { $0.progress = $0.isDone ? 0 : $0.goal } }
    func adjust(_ id: UUID, _ sign: Double) { mutate(id) { h in h.progress = max(0, min(h.goal, h.progress + sign * h.step)) } }
    func clearPhoto(_ id: UUID) { mutate(id) { $0.photo = nil } }

    func uploadPhoto(_ id: UUID) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) { mutate(id) { $0.photo = img } }
    }

    /// PROTOTYPE stub: the real build opens the Mac webcam (AVFoundation) in the popover.
    func capturePhoto(_ id: UUID) {
        mutate(id) { $0.photo = NSImage(systemSymbolName: "person.crop.square.fill", accessibilityDescription: nil) }
    }

    // MARK: setup actions

    func addHabit() { customHabits.append(Habit(title: "New habit")) }
    func removeHabit(_ id: UUID) { customHabits.removeAll { $0.id == id } }
    func addReminder() { reminders.append(Reminder(time: Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!, label: "Reminder")) }
    func removeReminder(_ id: UUID) { reminders.removeAll { $0.id == id } }
    func shiftStart(_ days: Int) { startDate = Calendar.current.date(byAdding: .day, value: days, to: startDate)! }
    func shiftReminder(_ id: UUID, minutes: Int) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        reminders[i].time = Calendar.current.date(byAdding: .minute, value: minutes, to: reminders[i].time)!
    }

    func cycle(_ step: Int) {
        let i = Store.variants.firstIndex(of: variant) ?? 0
        let n = Store.variants.count
        variant = Store.variants[(i + step + n) % n]
    }

    func celebrate() {
        let t = Date()
        celebrateAt = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.celebrateAt == t { self?.celebrateAt = nil }
        }
    }

    private func mutate(_ id: UUID, _ f: (inout Habit) -> Void) {
        let wasDone = allDone
        if let i = hardHabits.firstIndex(where: { $0.id == id }) { f(&hardHabits[i]) }
        if let i = customHabits.firstIndex(where: { $0.id == id }) { f(&customHabits[i]) }
        if !wasDone && allDone { celebrate() }
    }
}

// MARK: international formatting (SI units, 24 h clock, day-month dates)

private let gb = Locale(identifier: "en_GB")

func fmt(_ v: Double) -> String {
    if v == v.rounded() { return String(Int(v)) }
    return String(format: "%.2f", v).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
}

extension Date {
    var dayMonth: String { formatted(Date.FormatStyle(locale: gb).day().month(.abbreviated)) }
    var hm: String { formatted(Date.FormatStyle(locale: gb).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}
