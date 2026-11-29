import Foundation

/// One run of 75 days: the calendar and progress rules, with no disk, no images and no UI.
/// The clock comes in through `now`, so a test can fix "today". `Store` holds one and delegates to it.
struct Challenge {
    static let totalDays = 75

    var preset: Preset
    var startDate: Date
    var customHabits: [Habit]
    var logs: [String: DayLog]
    /// The clock. Required (no default), so no caller reads the real time by accident.
    let now: () -> Date
    /// "Does the photo file with this name exist?" A logged name alone does not make a photo habit done.
    var hasPhoto: (String) -> Bool

    init(preset: Preset = .hard75, startDate: Date, customHabits: [Habit] = [], logs: [String: DayLog] = [:],
         now: @escaping () -> Date, hasPhoto: @escaping (String) -> Bool = { _ in true }) {
        self.preset = preset
        self.startDate = startDate
        self.customHabits = customHabits
        self.logs = logs
        self.now = now
        self.hasPhoto = hasPhoto
    }

    // MARK: days

    /// The habits of the current program (they apply today and in the future).
    var habits: [Habit] { preset == .hard75 ? Habit.hard75 : customHabits }

    /// The habits that applied on a given day: past days keep their own copy.
    func habits(on day: Int) -> [Habit] {
        day == today ? habits : (logs[key(day)]?.habits ?? habits)
    }

    /// Today's challenge day number (1...75).
    var today: Int {
        let cal = Calendar.current
        let d = (cal.dateComponents([.day], from: startDate, to: cal.startOfDay(for: now())).day ?? 0) + 1
        return max(1, min(Self.totalDays, d))
    }
    func date(of day: Int) -> Date { Calendar.current.date(byAdding: .day, value: day - 1, to: startDate)! }
    func key(_ day: Int) -> String { date(of: day).dayKey }
    var endDate: Date { date(of: Self.totalDays) }

    // MARK: progress

    /// One habit of one day, read from the log without loading any image.
    private func rows(_ day: Int) -> [(done: Bool, fraction: Double)] {
        let log = logs[key(day)]
        return habits(on: day).map { h in
            let progress = log?.progress[h.id.uuidString] ?? 0
            let photo = log?.photos[h.id.uuidString].map(hasPhoto) ?? false
            return (h.isDone(progress: progress, hasPhoto: photo), h.fraction(progress: progress, hasPhoto: photo))
        }
    }

    func isComplete(_ day: Int) -> Bool { let r = rows(day); return !r.isEmpty && r.allSatisfy(\.done) }
    func fraction(_ day: Int) -> Double { let r = rows(day); return r.isEmpty ? 0 : r.map(\.fraction).reduce(0, +) / Double(r.count) }
    func doneCount(_ day: Int) -> Int { rows(day).filter(\.done).count }
    func mood(_ day: Int) -> Int? { logs[key(day)]?.mood }

    var completedDays: Int { (1...today).filter(isComplete).count }
    /// Past days with something not logged. A miss never resets the challenge; it stays open to fix.
    var openDays: [Int] { (1..<today).filter { !isComplete($0) } }
    var daysToGo: Int { Self.totalDays - today + (isComplete(today) ? 0 : 1) }
    var streak: Int {
        var d = isComplete(today) ? today : today - 1
        var n = 0
        while d >= 1 && isComplete(d) { n += 1; d -= 1 }
        return n
    }
    var roughDays: Int { (1...today).filter { isComplete($0) && (mood($0) ?? 5) <= 2 }.count }
}

extension Habit {
    /// The one "is this habit done" rule. A photo habit needs its file; the others need the goal (within a rounding gap).
    func isDone(progress: Double, hasPhoto: Bool) -> Bool {
        kind == .photo ? hasPhoto : progress >= goal - 0.0001
    }
    func fraction(progress: Double, hasPhoto: Bool) -> Double {
        kind == .photo ? (hasPhoto ? 1 : 0) : min(progress / max(goal, 0.0001), 1)
    }
}
