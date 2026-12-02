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
    var isDone: Bool { habit.isDone(progress: progress, hasPhoto: photo != nil) }
    var fraction: Double { habit.fraction(progress: progress, hasPhoto: photo != nil) }
    var counterText: String { "\(fmt(progress)) / \(fmt(habit.goal)) \(habit.unit)" }
}

/// Actions that end the current challenge. They wait for the user to confirm.
enum PendingConfirm: Equatable {
    case switchProgram(Preset)
    case startOver
}

/// One saved photo: the day it belongs to and the habit it was taken for.
struct PhotoRef: Equatable {
    let day: Int
    let habit: UUID
}

final class Store: ObservableObject {
    /// The app's store, saved to disk.
    static let live = Store(persistence: DiskPersistence())

    // saved
    /// The calendar and progress rules, with the four saved challenge fields. One source of truth:
    /// every write to `preset`, `startDate`, `customHabits` or `logs` below writes this, so one change = one signal.
    @Published private(set) var challenge: Challenge
    @Published var reminders: [Reminder]
    @Published var cameraTimer: CameraTimer

    var preset: Preset { get { challenge.preset } set { challenge.preset = newValue } }
    var startDate: Date {
        get { challenge.startDate }
        set { challenge.startDate = newValue; selectedDay = today }   // a new start date moves the view to today
    }
    var customHabits: [Habit] { get { challenge.customHabits } set { challenge.customHabits = newValue } }
    var logs: [String: DayLog] { get { challenge.logs } set { challenge.logs = newValue } }

    // UI only
    @Published var selectedDay: Int = 1
    @Published var showSetup = false
    /// Notification permission. `.unknown` until `startReminders()` reads it; only `Store.live` ever does.
    @Published var alertStatus: AlertStatus = .unknown
    @Published var pendingConfirm: PendingConfirm? = nil
    @Published var cameraHabit: UUID? = nil
    /// The saved photo shown large, or nil. It is drawn over the right pane.
    @Published var viewedPhoto: PhotoRef? = nil
    @Published var celebration: (day: Int, at: Date)? = nil
    var frozenCelebration: Double? = nil   // snapshots only

    var totalDays: Int { Challenge.totalDays }
    private let persistence: any Persistence
    private let photos: PhotoLibrary
    private var autosave: AnyCancellable?
    private var alerts: ReminderAlerts?

    /// `MemoryPersistence` keeps everything in memory (snapshots, previews) and is never autosaved.
    init(persistence: any Persistence) {
        self.persistence = persistence
        photos = PhotoLibrary(persistence)
        let saved = persistence.load() ?? .firstRun()
        challenge = Challenge(preset: saved.preset,
                              startDate: saved.startDate,
                              customHabits: saved.customHabits,
                              logs: saved.logs,
                              now: { .now })
        reminders = saved.reminders
        cameraTimer = CameraTimer(saved: saved.cameraTimer?.value)
        selectedDay = today
        // A photo habit is done only when its file loads. The photo cache stays in PhotoLibrary, so Challenge asks.
        challenge.hasPhoto = { [weak self] name in self?.photos.image(named: name) != nil }
        if persistence.isDurable {
            autosave = objectWillChange
                .debounce(for: .milliseconds(500), scheduler: RunLoop.main)
                .sink { [weak self] in self?.save() }
        }
    }

    func save() {
        // Today's log always records the habits that apply today. Write back only on a real change:
        // an unconditional write would signal, autosave would run again, and that would loop.
        var c = challenge
        if c.recordTodayHabits() { challenge = c }
        persistence.save(snapshot)
    }

    /// With the read block in `init`, the only place that copies fields between `TallyData` and `Store`.
    private var snapshot: TallyData {
        TallyData(preset: preset, startDate: startDate, customHabits: customHabits, reminders: reminders, logs: logs, cameraTimer: LenientInt(cameraTimer.rawValue))
    }

    // MARK: days

    /// The calendar and progress rules live in `Challenge`; these members keep the names the Views use.
    var habits: [Habit] { challenge.habits }
    func habits(on day: Int) -> [Habit] { challenge.habits(on: day) }
    var today: Int { challenge.today }
    var isViewingToday: Bool { selectedDay == today }
    func date(of day: Int) -> Date { challenge.date(of: day) }
    func key(_ day: Int) -> String { challenge.key(day) }
    var endDate: Date { challenge.endDate }

    func entries(_ day: Int) -> [HabitEntry] {
        let log = logs[key(day)]
        return habits(on: day).map { h in
            HabitEntry(habit: h, progress: log?.progress[h.id.uuidString] ?? 0,
                       photo: log?.photos[h.id.uuidString].flatMap(photos.image(named:)))
        }
    }
    var entries: [HabitEntry] { entries(selectedDay) }

    func isComplete(_ day: Int) -> Bool { challenge.isComplete(day) }
    func fraction(_ day: Int) -> Double { challenge.fraction(day) }
    func doneCount(_ day: Int) -> Int { challenge.doneCount(day) }
    func mood(_ day: Int) -> Int? { challenge.mood(day) }

    var completedDays: Int { challenge.completedDays }
    var openDays: [Int] { challenge.openDays }
    var daysToGo: Int { challenge.daysToGo }
    var streak: Int { challenge.streak }
    var roughDays: Int { challenge.roughDays }

    func select(_ day: Int) {
        guard cameraHabit == nil, viewedPhoto == nil else { return }   // the day must not change under an open camera or photo
        selectedDay = max(1, min(today, day))
    }

    // MARK: logging (always on the selected day)

    func toggle(_ id: UUID) { let day = selectedDay; apply(day: day) { $0.toggle(id, on: day) } }
    func adjust(_ id: UUID, _ sign: Double) { let day = selectedDay; apply(day: day) { $0.adjust(id, sign, on: day) } }
    func setMood(_ m: Int) { let day = selectedDay; apply(day: day) { $0.setMood(m, on: day) } }

    func uploadPhoto(_ id: UUID) {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) { setPhoto(id, img) }
    }

    /// Opens the camera overlay for a photo habit of the selected day.
    func openCamera(_ id: UUID) {
        guard viewedPhoto == nil, habits(on: selectedDay).contains(where: { $0.id == id && $0.kind == .photo }) else { return }
        cameraHabit = id
    }
    func cancelCamera() { cameraHabit = nil }
    func useCameraPhoto(_ image: NSImage) {
        guard let id = cameraHabit else { return }
        setPhoto(id, image)
        cameraHabit = nil
    }

    /// Shows the saved photo of a habit on the selected day. Does nothing when that habit has no photo.
    func viewPhoto(_ id: UUID) {
        guard cameraHabit == nil, entries(selectedDay).contains(where: { $0.id == id && $0.photo != nil }) else { return }
        viewedPhoto = PhotoRef(day: selectedDay, habit: id)
    }
    func closePhoto() { viewedPhoto = nil }

    /// Every saved photo from day 1 to today, oldest first (one day's photos in habit order).
    var photoTimeline: [PhotoRef] {
        (1...max(1, today)).flatMap { day in
            entries(day).filter { $0.photo != nil }.map { PhotoRef(day: day, habit: $0.id) }
        }
    }
    func photo(_ ref: PhotoRef) -> NSImage? { entries(ref.day).first { $0.id == ref.habit }?.photo }

    /// Moves the view to the previous (-1) or next (+1) photo, across days. It stops at the first and last photo.
    /// The selected day follows the photo. This is the one place that changes the day while a view is open.
    func stepPhoto(_ delta: Int) {
        guard let v = viewedPhoto else { return }
        let line = photoTimeline
        guard let i = line.firstIndex(of: v) else { return }
        let j = max(0, min(line.count - 1, i + (delta < 0 ? -1 : 1)))
        guard j != i else { return }
        viewedPhoto = line[j]
        selectedDay = line[j].day
    }
    /// Closes the view when the photo it shows is no longer there (cleared, habit removed, challenge restarted).
    private func closePhotoIfGone() {
        guard let v = viewedPhoto else { return }
        if !entries(v.day).contains(where: { $0.id == v.habit && $0.photo != nil }) { viewedPhoto = nil }
    }

    func setPhoto(_ id: UUID, _ image: NSImage) {
        let name = photos.add(image, dayKey: key(selectedDay), habit: id)
        edit { $0.photos[id.uuidString] = name }
    }

    func clearPhoto(_ id: UUID) {
        if let name = logs[key(selectedDay)]?.photos[id.uuidString] { photos.remove(name) }
        edit { $0.photos[id.uuidString] = nil }
        closePhotoIfGone()
    }

    private func edit(_ f: (inout DayLog) -> Void) {
        let day = selectedDay
        apply(day: day) { $0.edit(day: day, f) }
    }

    /// Runs a Challenge edit on a copy and writes it back only when it changed something.
    /// One write = one objectWillChange, like the old `logs[key] = log`. A no-op edit sends nothing.
    private func apply(day: Int, _ f: (inout Challenge) -> Challenge.LogResult) {
        var c = challenge
        let result = f(&c)
        guard result != .unchanged else { return }
        challenge = c
        if result == .completedDay { celebrate(day) }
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
        viewedPhoto = nil
        photos.removeAll()
        logs = [:]
        preset = p
        startDate = Calendar.current.startOfDay(for: .now)
        selectedDay = 1
    }

    func addHabit() { customHabits.append(Habit(title: "New habit")) }
    func removeHabit(_ id: UUID) { customHabits.removeAll { $0.id == id }; closePhotoIfGone() }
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
        let s = Store(persistence: MemoryPersistence())
        s.startDate = Calendar.current.date(byAdding: .day, value: -22, to: Calendar.current.startOfDay(for: .now))!
        let moods = [4, 3, 5, 4, 2, 1, 2, 4, 5, 3, 4, 2, 1, 3, 5, 3, 2, 4, 5, 4, 3, 2]
        let photo = NSImage(systemSymbolName: "person.crop.square.fill", accessibilityDescription: nil)!
        let hard = Habit.hard75
        for d in 1...22 {
            var log = DayLog(habits: hard, mood: moods[d - 1])
            for h in hard {
                if h.kind == .photo {
                    let name = "sample-\(d).jpg"
                    s.photos.preload(photo, named: name)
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
