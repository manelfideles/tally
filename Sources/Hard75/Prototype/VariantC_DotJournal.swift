// PROTOTYPE — variant C. Delete when a design wins (see NOTES.md).
// Idea: the Pinterest "printable tracker" look. Paper, serif type, 75 dots as the hero.
import SwiftUI

struct VariantC: View {
    @EnvironmentObject var store: Store

    private let paper = Color(red: 0.96, green: 0.93, blue: 0.88)
    private let ink = Color(red: 0.17, green: 0.15, blue: 0.13)
    private let faded = Color(red: 0.17, green: 0.15, blue: 0.13).opacity(0.35)
    private let terracotta = Color(red: 0.77, green: 0.33, blue: 0.18)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(alignment: .lastTextBaseline) {
                Text("75 HARD").font(.system(size: 18, weight: .bold, design: .serif)).tracking(3)
                Spacer()
                Text("Day \(store.day) · \(Date.now.short)").font(.system(size: 12, design: .serif)).italic()
            }
            .foregroundStyle(ink)

            // 75-dot grid: total progress, with today as a partial ring
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(14), spacing: 5), count: 15), spacing: 5) {
                    ForEach(1...store.totalDays, id: \.self) { dot($0) }
                }
                HStack {
                    Text("\(store.completedDays) days down").foregroundStyle(ink)
                    Text("·").foregroundStyle(faded)
                    Text("\(store.totalDays - store.completedDays) to go").foregroundStyle(faded)
                    Spacer()
                    Text("today \(store.doneCount)/\(store.tasks.count)").foregroundStyle(terracotta)
                }
                .font(.system(size: 11, design: .serif))
            }

            dashed

            // Today's list, journal style
            VStack(alignment: .leading, spacing: 9) {
                ForEach(store.tasks) { row($0) }
            }

            dashed

            // Daily note (premium "journal" feature)
            VStack(alignment: .leading, spacing: 3) {
                Text("NOTE").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(faded)
                Text("“\(store.note)”").font(.system(size: 12, design: .serif)).italic().foregroundStyle(ink)
            }
        }
        .padding(18)
        .frame(width: 330)
        .background(paper)
    }

    private var dashed: some View {
        Rectangle()
            .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .foregroundStyle(faded)
            .frame(height: 1)
    }

    @ViewBuilder private func dot(_ n: Int) -> some View {
        if n <= store.completedDays {
            Circle().fill(ink).frame(width: 14, height: 14)
        } else if n == store.day {
            ZStack {
                Circle().stroke(faded, lineWidth: 1)
                Circle().trim(from: 0, to: store.todayFraction)
                    .stroke(terracotta, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
        } else {
            Circle().stroke(faded, lineWidth: 1).frame(width: 14, height: 14)
        }
    }

    private func row(_ t: HardTask) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Button { store.toggle(t.id) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 2).stroke(ink, lineWidth: 1.2).frame(width: 14, height: 14)
                    if t.isDone {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(terracotta)
                    }
                }
            }
            .buttonStyle(.plain)

            Text(t.title)
                .font(.system(size: 13, design: .serif))
                .foregroundStyle(t.isDone ? faded : ink)
                .strikethrough(t.isDone, color: terracotta)

            Spacer()

            if t.id == "water" {
                // One droplet per bottle; tap a droplet to set the count.
                HStack(spacing: 2) {
                    ForEach(1...t.goal, id: \.self) { i in
                        Button { store.adjust(t.id, by: i - t.progress) } label: {
                            Image(systemName: i <= t.progress ? "drop.fill" : "drop")
                                .font(.system(size: 10))
                                .foregroundStyle(i <= t.progress ? terracotta : faded)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if t.isCounter {
                Button { store.bump(t.id) } label: {
                    Text("\(t.progress) / \(t.goal) \(t.unit)")
                        .font(.system(size: 11, design: .serif)).italic()
                        .foregroundStyle(t.isDone ? faded : ink)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .overlay(Capsule().stroke(faded, lineWidth: 1))
                }
                .buttonStyle(.plain)
            } else {
                Text(t.detail).font(.system(size: 10, design: .serif)).italic().foregroundStyle(faded).lineLimit(1)
            }
        }
    }
}
