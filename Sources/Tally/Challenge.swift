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

    /// The one "does this day count" rule. Every past day counts, complete or not, so a missed goal never breaks the
    /// challenge. Today counts only once it is complete. Past days stay editable.
    func isCounted(_ day: Int) -> Bool { day < today || isComplete(day) }

    var completedDays: Int { (1...today).filter(isCounted).count }
    var daysToGo: Int { Self.totalDays - today + (isComplete(today) ? 0 : 1) }
    /// Consecutive counted days up to today (or up to yesterday while today is open). Every past day counts, so this
    /// is that day number.
    var streak: Int {
        var d = isCounted(today) ? today : today - 1
        var n = 0
        while d >= 1 && isCounted(d) { n += 1; d -= 1 }
        return n
    }
    var roughDays: Int { (1...today).filter { isCounted($0) && (mood($0) ?? 5) <= 2 }.count }

    // MARK: logging

    /// What a log edit did, so the caller knows whether to write the change back and whether to celebrate.
    enum LogResult { case unchanged, logged, completedDay }

    /// Edits one day's log. The first edit of a day stores a copy of that day's habits.
    @discardableResult
    mutating func edit(day: Int, _ f: (inout DayLog) -> Void) -> LogResult {
        let wasComplete = isComplete(day)
        var log = logs[key(day)] ?? DayLog()
        if log.habits == nil { log.habits = habits(on: day) }
        f(&log)
        logs[key(day)] = log
        return !wasComplete && isComplete(day) ? .completedDay : .logged
    }

    /// An unknown habit id writes nothing.
    @discardableResult
    mutating func toggle(_ id: UUID, on day: Int) -> LogResult {
        guard let h = habits(on: day).first(where: { $0.id == id }) else { return .unchanged }
        return edit(day: day) { log in
            let done = (log.progress[id.uuidString] ?? 0) >= h.goal - 0.0001
            log.progress[id.uuidString] = done ? 0 : h.goal
        }
    }

    @discardableResult
    mutating func adjust(_ id: UUID, _ sign: Double, on day: Int) -> LogResult {
        guard let h = habits(on: day).first(where: { $0.id == id }) else { return .unchanged }
        return edit(day: day) { log in
            log.progress[id.uuidString] = max(0, min(h.goal, (log.progress[id.uuidString] ?? 0) + sign * h.step))
        }
    }

    @discardableResult
    mutating func setMood(_ m: Int, on day: Int) -> LogResult { edit(day: day) { $0.mood = m } }

    /// Today's log always records the habits that apply today. Returns true only when it changed something,
    /// so the caller can write back on a real change and never in a loop.
    @discardableResult
    mutating func recordTodayHabits() -> Bool {
        let k = key(today)
        let current = habits   // a local: `habits` reads `self`, which `logs[k]?.habits = ...` is modifying
        if logs[k] != nil && logs[k]?.habits != current {
            logs[k]?.habits = current
            return true
        }
        return false
    }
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
