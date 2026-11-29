// PROTOTYPE — variant A. Delete when a design wins (see NOTES.md).
// Idea: native, Things/Reminders-like checklist. Two thin bars on top. Text first.
import SwiftUI

struct VariantA: View {
    @EnvironmentObject var store: Store

    private let bg = Color(red: 0.98, green: 0.98, blue: 0.97)
    private let ink = Color(red: 0.11, green: 0.11, blue: 0.12)
    private let muted = Color(red: 0.55, green: 0.55, blue: 0.58)
    private let accent = Color(red: 0.20, green: 0.67, blue: 0.38)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .firstTextBaseline) {
                Text("Day \(store.day)").font(.system(size: 22, weight: .bold)).foregroundStyle(ink)
                Text("of \(store.totalDays)").font(.system(size: 13)).foregroundStyle(muted)
                Spacer()
                Label("\(store.streak)-day streak", systemImage: "flame.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.orange.opacity(0.12)))
            }

            // Progress bars
            VStack(spacing: 8) {
                bar("Today", "\(store.doneCount)/\(store.tasks.count) tasks", store.todayFraction, accent)
                bar("Challenge", "\(store.completedDays)/\(store.totalDays) days · \(Int(store.totalFraction * 100))%", store.totalFraction, ink)
            }

            Divider()

            // Checklist
            VStack(spacing: 10) {
                ForEach(store.tasks) { row($0) }
            }

            Divider()

            // Footer: premium-style hints
            HStack {
                Label("Reminder \(store.reminder)", systemImage: "bell")
                Spacer()
                Text("\(store.startDate.short) → \(store.endDate.short)")
            }
            .font(.system(size: 11))
            .foregroundStyle(muted)
        }
        .padding(16)
        .frame(width: 320)
        .background(bg)
    }

    private func bar(_ title: String, _ value: String, _ f: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(ink)
                Spacer()
                Text(value).font(.system(size: 11)).monospacedDigit().foregroundStyle(muted)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.12))
                    Capsule().fill(color).frame(width: max(6, g.size.width * f))
                }
            }
            .frame(height: 6)
        }
    }

    private func row(_ t: HardTask) -> some View {
        HStack(spacing: 10) {
            Button { store.toggle(t.id) } label: {
                Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(t.isDone ? accent : muted)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(t.title)
                    .font(.system(size: 13, weight: .medium))
                    .strikethrough(t.isDone)
                    .foregroundStyle(t.isDone ? muted : ink)
                Text(t.detail).font(.system(size: 11)).foregroundStyle(muted)
            }

            Spacer()

            if t.isCounter {
                HStack(spacing: 6) {
                    step("minus") { store.adjust(t.id, by: -1) }
                    Text("\(t.progress)/\(t.goal)")
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .foregroundStyle(ink).frame(minWidth: 34)
                    step("plus") { store.adjust(t.id, by: 1) }
                }
            } else {
                Image(systemName: t.symbol).font(.system(size: 12)).foregroundStyle(muted.opacity(0.7))
            }
        }
    }

    private func step(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(ink.opacity(0.07)))
                .foregroundStyle(ink)
        }
        .buttonStyle(.plain)
    }
}
