// PROTOTYPE — variant B. Delete when a design wins (see NOTES.md).
// Idea: dark, bold "fitness" dashboard. Rings are the hero; tasks are tap-to-fill tiles.
import SwiftUI

struct VariantB: View {
    @EnvironmentObject var store: Store

    private let bg = Color(red: 0.07, green: 0.07, blue: 0.08)
    private let tile = Color(red: 0.12, green: 0.12, blue: 0.13)
    private let fire = [Color(red: 1.0, green: 0.23, blue: 0.19), Color(red: 1.0, green: 0.58, blue: 0.0)]
    private let gold = [Color(red: 1.0, green: 0.84, blue: 0.04), Color(red: 1.0, green: 0.95, blue: 0.5)]
    private let dim = Color.white.opacity(0.5)

    var body: some View {
        VStack(spacing: 16) {
            // Hero rings
            HStack(spacing: 18) {
                ZStack {
                    Ring(fraction: store.totalFraction, width: 13, colors: fire).frame(width: 128, height: 128)
                    Ring(fraction: store.todayFraction, width: 13, colors: gold).frame(width: 92, height: 92)
                    VStack(spacing: -2) {
                        Text("\(store.day)").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                        Text("DAY").font(.system(size: 9, weight: .bold)).tracking(2).foregroundStyle(dim)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    legend("TODAY", "\(Int(store.todayFraction * 100))%", "\(store.doneCount) of \(store.tasks.count) done", gold[0])
                    legend("CHALLENGE", "\(Int(store.totalFraction * 100))%", "\(store.totalDays - store.completedDays) days left", fire[0])
                }
                Spacer(minLength: 0)
            }

            // Task tiles
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(store.tasks) { t in
                    Button { store.bump(t.id) } label: { tileView(t) }.buttonStyle(.plain)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(fire[1])
                Text("Miss one task and you restart at Day 1.")
                Spacer()
                Text("Tap tiles to log").foregroundStyle(dim.opacity(0.6))
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(dim)
        }
        .padding(16)
        .frame(width: 340)
        .background(bg)
    }

    private func legend(_ label: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(color)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text(sub).font(.system(size: 10)).foregroundStyle(dim)
        }
    }

    private func tileView(_ t: HardTask) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 14).fill(tile)
            GeometryReader { g in
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Rectangle()
                        .fill(LinearGradient(colors: t.isDone ? fire : fire.map { $0.opacity(0.45) }, startPoint: .bottom, endPoint: .top))
                        .frame(height: g.size.height * t.fraction)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: t.symbol).font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if t.isDone { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)) }
                }
                Spacer()
                Text(t.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Text(t.isCounter ? "\(t.progress)/\(t.goal) \(t.unit)" : (t.isDone ? "Done" : "Tap to log"))
                    .font(.system(size: 9, weight: .medium)).opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding(10)
        }
        .frame(height: 86)
    }
}

struct Ring: View {
    var fraction: Double
    var width: CGFloat
    var colors: [Color]

    var body: some View {
        ZStack {
            Circle().stroke(colors[0].opacity(0.18), lineWidth: width)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
