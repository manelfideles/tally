import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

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

/// Actions that end the current challenge. They wait for the user to confirm.
enum PendingConfirm: Equatable {
    case switchProgram(Preset)
    case startOver
}

final class Store: ObservableObject {
    /// The app's store, saved to disk.
    static let live = Store(storage: Storage())

    // saved
    @Published var preset: Preset
    @Published var startDate: Date { didSet { selectedDay = today } }
    @Published var customHabits: [Habit]
    @Published var reminders: [Reminder]
    @Published var logs: [String: DayLog]
    @Published var cameraTimer: CameraTimer

    // UI only
    @Published var selectedDay: Int = 1
    @Published var showSetup = false
    /// Notification permission. `.unknown` until `startReminders()` reads it; only `Store.live` ever does.
    @Published var alertStatus: AlertStatus = .unknown
    @Published var pendingConfirm: PendingConfirm? = nil
    @Published var cameraHabit: UUID? = nil
    @Published var celebration: (day: Int, at: Date)? = nil
    var frozenCelebration: Double? = nil   // snapshots only

    let totalDays = 75
    private let storage: Storage?
    private var photoCache: [String: NSImage] = [:]
    private var autosave: AnyCancellable?
    private var alerts: ReminderAlerts?

    /// `storage == nil` keeps everything in memory (snapshots, previews).
    init(storage: Storage?) {
        self.storage = storage
        let saved = storage?.load()
        preset = saved?.preset ?? .hard75
        startDate = saved?.startDate ?? Calendar.current.startOfDay(for: .now)
        customHabits = saved?.customHabits ?? Habit.customStarter
        reminders = saved?.reminders ?? Reminder.defaults
        logs = saved?.logs ?? [:]
        cameraTimer = CameraTimer(saved: saved?.cameraTimer?.value)
        selectedDay = today
        if storage != nil {
            autosave = objectWillChange
                .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
                .sink { [weak self] in self?.save() }
        }
    }

    func save() {
        guard let storage else { return }
        // Today's log always records the habits that apply today.
        let k = key(today)
        if logs[k] != nil && logs[k]?.habits != habits { logs[k]?.habits = habits }
        storage.save(TallyData(preset: preset, startDate: startDate, customHabits: customHabits, reminders: reminders, logs: logs, cameraTimer: LenientInt(cameraTimer.rawValue)))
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
        let d = (Calendar.current.dateComponents([.day], from: startDate, to: Calendar.current.startOfDay(for: .now)).day ?? 0) + 1
        return max(1, min(totalDays, d))
    }
    var isViewingToday: Bool { selectedDay == today }
    func date(of day: Int) -> Date { Calendar.current.date(byAdding: .day, value: day - 1, to: startDate)! }
    func key(_ day: Int) -> String { date(of: day).dayKey }
    var endDate: Date { date(of: totalDays) }

    func entries(_ day: Int) -> [HabitEntry] {
        let log = logs[key(day)]
        return habits(on: day).map { h in
            HabitEntry(habit: h, progress: log?.progress[h.id.uuidString] ?? 0,
                       photo: log?.photos[h.id.uuidString].flatMap(photo(named:)))
        }
    }
    var entries: [HabitEntry] { entries(selectedDay) }

    func isComplete(_ day: Int) -> Bool { let e = entries(day); return !e.isEmpty && e.allSatisfy(\.isDone) }
    func fraction(_ day: Int) -> Double { let e = entries(day); return e.isEmpty ? 0 : e.map(\.fraction).reduce(0, +) / Double(e.count) }
    func doneCount(_ day: Int) -> Int { entries(day).filter(\.isDone).count }
    func mood(_ day: Int) -> Int? { logs[key(day)]?.mood }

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

    func select(_ day: Int) {
        guard cameraHabit == nil else { return }   // the day must not change under an open camera
        selectedDay = max(1, min(today, day))
    }

    // MARK: logging (always on the selected day)

    func toggle(_ id: UUID) {
        guard let h = habits(on: selectedDay).first(where: { $0.id == id }) else { return }
        edit { log in
            let done = (log.progress[id.uuidString] ?? 0) >= h.goal - 0.0001
            log.progress[id.uuidString] = done ? 0 : h.goal
        }
    }
    func adjust(_ id: UUID, _ sign: Double) {
        guard let h = habits(on: selectedDay).first(where: { $0.id == id }) else { return }
        edit { log in log.progress[id.uuidString] = max(0, min(h.goal, (log.progress[id.uuidString] ?? 0) + sign * h.step)) }
    }
    func setMood(_ m: Int) { edit { $0.mood = m } }

    func uploadPhoto(_ id: UUID) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) { setPhoto(id, img) }
    }

    /// Opens the camera overlay for a photo habit of the selected day.
    func openCamera(_ id: UUID) {
        guard habits(on: selectedDay).contains(where: { $0.id == id && $0.kind == .photo }) else { return }
        cameraHabit = id
    }
    func cancelCamera() { cameraHabit = nil }
    func useCameraPhoto(_ image: NSImage) {
        guard let id = cameraHabit else { return }
        setPhoto(id, image)
        cameraHabit = nil
    }

    func setPhoto(_ id: UUID, _ image: NSImage) {
        let name = "\(key(selectedDay))_\(id.uuidString.prefix(8)).jpg"
        if let c = compressedJPEG(image) {
            storage?.writePhoto(c.data, name: name)
            photoCache[name] = c.image
        } else {
            photoCache[name] = image
        }
        edit { $0.photos[id.uuidString] = name }
    }

    func clearPhoto(_ id: UUID) {
        if let name = logs[key(selectedDay)]?.photos[id.uuidString] {
            storage?.deletePhoto(name)
            photoCache[name] = nil
        }
        edit { $0.photos[id.uuidString] = nil }
    }

    private func photo(named name: String) -> NSImage? {
        if let img = photoCache[name] { return img }
        let img = storage?.readPhoto(name)
        photoCache[name] = img
        return img
    }

    private func edit(_ f: (inout DayLog) -> Void) {
        let day = selectedDay
        let wasComplete = isComplete(day)
        var log = logs[key(day)] ?? DayLog()
        if log.habits == nil { log.habits = habits(on: day) }
        f(&log)
        logs[key(day)] = log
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

    /// Changing the program starts a new challenge, so it asks first.
    func requestProgram(_ p: Preset) { if p != preset { pendingConfirm = .switchProgram(p) } }
    func requestStartOver() { pendingConfirm = .startOver }
    func cancelConfirm() { pendingConfirm = nil }

    func confirm() {
        switch pendingConfirm {
        case .switchProgram(let p): startNewChallenge(p)
        case .startOver: startNewChallenge(preset)
        case nil: break
        }
        pendingConfirm = nil
    }

    /// One challenge at a time: clears all logs and photos and starts day 1 today.
    private func startNewChallenge(_ p: Preset) {
        storage?.deleteAllPhotos()
        photoCache = [:]
        logs = [:]
        preset = p
        startDate = Calendar.current.startOfDay(for: .now)
        selectedDay = 1
    }

    func addHabit() { customHabits.append(Habit(title: "New habit")) }
    func removeHabit(_ id: UUID) { customHabits.removeAll { $0.id == id } }
    func addReminder() { reminders.append(Reminder(minutes: 12 * 60, label: "Reminder")) }
    func removeReminder(_ id: UUID) { reminders.removeAll { $0.id == id } }
    func shiftStart(_ days: Int) { startDate = Calendar.current.date(byAdding: .day, value: days, to: startDate)! }
    func shiftReminder(_ id: UUID, minutes: Int) {
        guard let i = reminders.firstIndex(where: { $0.id == id }) else { return }
        reminders[i].minutes = (reminders[i].minutes + minutes + 1440) % 1440
    }
    /// Starts reminder alerts once. Unbundled (`make run`) there is no notification center: the feature stays off.
    func startReminders() {
        guard alerts == nil else { return }
        guard ReminderAlerts.isBundled else { alertStatus = .unbundled; return }
        let a = ReminderAlerts(
            service: SystemNotificationService(),
            input: ReminderInput(
                plan: { [weak self] in self?.reminderPlan() ?? [] },
                anyReminderOn: { [weak self] in !(self?.activeReminders.isEmpty ?? true) },
                report: { [weak self] s in if self?.alertStatus != s { self?.alertStatus = s } }))
        alerts = a
        a.start(changes: objectWillChange.eraseToAnyPublisher())
    }

    /// Re-reads the system permission (a no-op unbundled).
    func refreshAlertStatus() { alerts?.refreshStatus() }

    /// The alerts that should be pending now. `now` is a parameter so tests can fix it.
    func reminderPlan(now: Date = .now) -> [PlannedNotification] {
        let e = entries(today)
        return ReminderPlanner.plan(reminders: reminders, now: now, calendar: .current,
                                    habitCount: habits.count,
                                    leftToday: e.filter { !$0.isDone }.map { $0.habit.title },
                                    todayComplete: isComplete(today), lastDate: endDate)
    }
    var activeReminders: [Reminder] { reminders.filter(\.isOn).sorted { $0.minutes < $1.minutes } }
}

// MARK: - Sample data (snapshots and README screenshots)

extension Store {
    /// Day 23 of 75 Hard: 22 past days done except two forgotten logs, today half done.
    static func sample() -> Store {
        let s = Store(storage: nil)
        s.startDate = Calendar.current.date(byAdding: .day, value: -22, to: Calendar.current.startOfDay(for: .now))!
        let moods = [4, 3, 5, 4, 2, 1, 2, 4, 5, 3, 4, 2, 1, 3, 5, 3, 2, 4, 5, 4, 3, 2]
        let photo = NSImage(systemSymbolName: "person.crop.square.fill", accessibilityDescription: nil)!
        let hard = Habit.hard75
        for d in 1...22 {
            var log = DayLog(habits: hard, mood: moods[d - 1])
            for h in hard {
                if h.kind == .photo {
                    let name = "sample-\(d).jpg"
                    s.photoCache[name] = photo
                    log.photos[h.id.uuidString] = name
                } else {
                    log.progress[h.id.uuidString] = h.goal
                }
            }
            s.logs[s.key(d)] = log
        }
        s.logs[s.key(9)]?.progress[hard[3].id.uuidString] = 3.0   // forgot the last half litre
        s.logs[s.key(17)]?.progress[hard[4].id.uuidString] = 6    // forgot the last pages
        var t = DayLog(habits: hard, mood: 2)
        t.progress[hard[0].id.uuidString] = 1
        t.progress[hard[2].id.uuidString] = 1
        t.progress[hard[3].id.uuidString] = 2.5
        t.progress[hard[4].id.uuidString] = 4
        s.logs[s.key(23)] = t
        s.selectedDay = s.today
        return s
    }
}
