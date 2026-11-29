import SwiftUI

/// One of the daily 75 Hard rules. A plain checkbox has goal == 1.
/// A counter (water bottles, pages) has goal > 1.
struct HardTask: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    var progress: Int
    let goal: Int
    let unit: String

    var isCounter: Bool { goal > 1 }
    var isDone: Bool { progress >= goal }
    var fraction: Double { min(Double(progress) / Double(goal), 1) }
}

/// In-memory state only. Persistence is out of scope for the design prototype.
final class Store: ObservableObject {
    static let variants = ["A", "B", "C"]
    static let names = ["A": "Checklist", "B": "Rings", "C": "75-Dot Journal"]

    @Published var variant: String
    @Published var tasks: [HardTask]
    @Published var note = "Outdoor run in the rain. Legs heavy, head clear."

    let day = 23            // current challenge day (1...75)
    let totalDays = 75
    let reminder = "9:00 PM"

    init(variant: String) {
        self.variant = Store.variants.contains(variant) ? variant : "A"
        self.tasks = [
            HardTask(id: "w1", title: "Workout 1", detail: "45 min", symbol: "dumbbell.fill", progress: 1, goal: 1, unit: ""),
            HardTask(id: "w2", title: "Workout 2", detail: "45 min · outdoors", symbol: "figure.run", progress: 0, goal: 1, unit: ""),
            HardTask(id: "diet", title: "Follow diet", detail: "No cheat meals, no alcohol", symbol: "fork.knife", progress: 1, goal: 1, unit: ""),
            HardTask(id: "water", title: "Water", detail: "1 gallon", symbol: "drop.fill", progress: 5, goal: 8, unit: "bottles"),
            HardTask(id: "read", title: "Read", detail: "Non-fiction", symbol: "book.fill", progress: 4, goal: 10, unit: "pages"),
            HardTask(id: "photo", title: "Progress photo", detail: "Same spot, same light", symbol: "camera.fill", progress: 0, goal: 1, unit: ""),
        ]
    }

    // MARK: derived progress

    var doneCount: Int { tasks.filter(\.isDone).count }
    var todayFraction: Double { tasks.map(\.fraction).reduce(0, +) / Double(tasks.count) }
    var completedDays: Int { day - 1 + (doneCount == tasks.count ? 1 : 0) }
    var totalFraction: Double { Double(completedDays) / Double(totalDays) }
    var streak: Int { completedDays }   // 75 Hard: a miss resets to day 1, so streak == completed days

    var startDate: Date { Calendar.current.date(byAdding: .day, value: -(day - 1), to: .now)! }
    var endDate: Date { Calendar.current.date(byAdding: .day, value: totalDays - 1, to: startDate)! }

    // MARK: actions

    /// Checkbox semantics: done -> reset, not done -> fill to goal.
    func toggle(_ id: String) {
        mutate(id) { $0.progress = $0.isDone ? 0 : $0.goal }
    }

    /// Tap-to-count semantics: +1 until goal, then wrap to 0.
    func bump(_ id: String) {
        mutate(id) { $0.progress = $0.isDone ? 0 : $0.progress + 1 }
    }

    func adjust(_ id: String, by delta: Int) {
        mutate(id) { $0.progress = max(0, min($0.goal, $0.progress + delta)) }
    }

    func cycle(_ step: Int) {
        let i = Store.variants.firstIndex(of: variant) ?? 0
        let n = Store.variants.count
        variant = Store.variants[(i + step + n) % n]
    }

    private func mutate(_ id: String, _ f: (inout HardTask) -> Void) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        f(&tasks[i])
    }
}

extension Date {
    var short: String { formatted(.dateTime.month(.abbreviated).day()) }
}
