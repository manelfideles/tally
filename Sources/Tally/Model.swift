import Foundation

/// Program presets. Add a case to add a preset; the Setup dropdown lists them all.
enum Preset: String, CaseIterable, Codable { case hard75 = "75 Hard challenge", custom = "Custom" }

enum HabitKind: String, CaseIterable, Codable { case check = "Checkbox", counter = "Counter", photo = "Photo" }

/// SI-first units offered in the Setup dropdown.
let unitChoices = ["L", "ml", "km", "m", "min", "h", "kg", "pages", "reps", "steps"]
let stepChoices: [Double] = [0.1, 0.25, 0.5, 1, 5, 10, 100, 500, 1000]

/// The definition of a habit (what to do). What you logged lives in `DayLog`.
struct Habit: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var detail: String = ""
    var kind: HabitKind = .check
    var goal: Double = 1
    var step: Double = 1
    var unit: String = ""
}

/// Everything logged on one calendar day.
/// `habits` is a copy of the habits that applied that day, so editing or deleting a habit
/// later never changes a past day.
struct DayLog: Codable {
    var habits: [Habit]? = nil
    var progress: [String: Double] = [:]   // habit id -> amount
    var photos: [String: String] = [:]     // habit id -> file name in photos/
    var mood: Int? = nil
}

struct Reminder: Identifiable, Codable {
    var id = UUID()
    var minutes: Int          // minutes after midnight
    var label: String
    var isOn = true

    var timeText: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
}

/// Self-timer for the camera shutter. Raw value = seconds.
enum CameraTimer: Int, CaseIterable {
    case off = 0, s3 = 3, s5 = 5, s10 = 10

    static let `default`: CameraTimer = .s3
    var seconds: Int { rawValue }
    var label: String { self == .off ? "Off" : "\(rawValue) s" }

    /// Saved files hold plain seconds. A missing or unknown value gives the default and never breaks loading.
    init(saved seconds: Int?) { self = seconds.flatMap(CameraTimer.init(rawValue:)) ?? .default }
}

/// The whole saved state: one challenge at a time.
struct TallyData: Codable {
    var schemaVersion = 1
    var preset: Preset = .hard75
    var startDate: Date
    var customHabits: [Habit]
    var reminders: [Reminder]
    var logs: [String: DayLog] = [:]   // "yyyy-MM-dd" -> log
    /// Camera timer in seconds. Optional: old files have no key. Lenient: a bad value must not fail the whole decode.
    var cameraTimer: LenientInt? = nil
}

extension TallyData {
    /// A first run: no saved file. These are the defaults `Store` used to spell out one by one.
    static func firstRun() -> TallyData {
        TallyData(startDate: Calendar.current.startOfDay(for: .now), customHabits: Habit.customStarter, reminders: Reminder.defaults)
    }
}

/// An `Int` that decodes to `nil` instead of throwing when the saved value is not a whole number.
/// Use it for settings where a bad value should fall back to a default, never lose the file.
struct LenientInt: Codable, Equatable {
    var value: Int?
    init(_ value: Int?) { self.value = value }
    init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(Int.self) }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(value) }
}

extension Habit {
    /// The official 75 Hard rules. Fixed ids so saved logs always match.
    static let hard75: [Habit] = [
        Habit(id: fixedID(1), title: "Workout 1", detail: "45 min"),
        Habit(id: fixedID(2), title: "Workout 2", detail: "45 min, outdoors"),
        Habit(id: fixedID(3), title: "Follow diet", detail: "No cheat meals, no alcohol"),
        Habit(id: fixedID(4), title: "Water", kind: .counter, goal: 3.8, step: 0.5, unit: "L"),
        Habit(id: fixedID(5), title: "Read", detail: "Non-fiction", kind: .counter, goal: 10, step: 1, unit: "pages"),
        Habit(id: fixedID(6), title: "Progress photo", kind: .photo),
    ]

    static let customStarter: [Habit] = [
        Habit(title: "Meditate", detail: "10 min"),
        Habit(title: "Walk", kind: .counter, goal: 8, step: 1, unit: "km"),
        Habit(title: "Water", kind: .counter, goal: 2, step: 0.25, unit: "L"),
        Habit(title: "No sugar"),
        Habit(title: "Sleep by 23:00"),
    ]

    private static func fixedID(_ n: Int) -> UUID { UUID(uuidString: String(format: "75000000-0000-0000-0000-%012d", n))! }
}

extension Reminder {
    static let defaults = [
        Reminder(minutes: 7 * 60, label: "Morning workout"),
        Reminder(minutes: 13 * 60, label: "Water check"),
        Reminder(minutes: 21 * 60, label: "Close the day"),
    ]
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

    /// Stable key for a calendar day in the user's time zone, e.g. "2026-11-29".
    var dayKey: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}
