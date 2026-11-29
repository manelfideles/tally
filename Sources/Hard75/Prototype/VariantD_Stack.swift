// PROTOTYPE — variant D "Stack". Delete when a design wins (see NOTES.md).
// One column. Watch-style true black (or iOS grey in light mode), full-width high-contrast rows,
// a slim 75-dot strip on top, mood faces, dates + reminders in the footer.
import SwiftUI

struct VariantD: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme

    var theme: Theme {
        scheme == .dark
            ? Theme(bg: .black, card: rgb(0x1C1C1E), text: .white, muted: rgb(0x8E8E93), accent: rgb(0x30D158), onAccent: .black)
            : Theme(bg: rgb(0xF2F2F7), card: .white, text: .black, muted: rgb(0x6C6C70), accent: rgb(0x248A3D), onAccent: .white)
    }
    private let tints = [rgb(0xFF375F), rgb(0x30D158), rgb(0xFF9F0A), rgb(0x64D2FF), rgb(0xFFD60A), rgb(0xBF5AF2), rgb(0x0A84FF)]

    var body: some View {
        Group {
            if store.showSetup { SetupPanel(theme: theme) } else { today }
        }
        .frame(width: 340)
        .background(theme.bg)
        .celebrationOverlay(theme)
    }

    private var today: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: day + streak chip
            HStack(alignment: .firstTextBaseline) {
                Text("Day \(store.day)").font(.system(size: 26, weight: .heavy, design: .rounded))
                Text("of \(store.totalDays)").font(.system(size: 13, weight: .medium)).foregroundStyle(theme.muted)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                    Text("\(store.streak)").font(.system(size: 15, weight: .heavy, design: .rounded))
                    Text("day streak").font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(LinearGradient(colors: [rgb(0xFFD60A), rgb(0xFF9F0A)], startPoint: .leading, endPoint: .trailing)))
            }

            // Slim 75-dot strip + days down / to go
            VStack(alignment: .leading, spacing: 6) {
                DotGrid(columns: 25, dot: 8, spacing: 4.5, done: theme.accent, empty: theme.muted.opacity(0.25), today: rgb(0xFFD60A))
                HStack(spacing: 4) {
                    Text("\(store.completedDays) days down").fontWeight(.semibold)
                    Text("· \(store.daysToGo) to go").foregroundStyle(theme.muted)
                    Spacer()
                    Text("\(store.startDate.dayMonth) → \(store.endDate.dayMonth)").foregroundStyle(theme.muted)
                }
                .font(.system(size: 11))
            }

            // Habit rows
            HStack {
                Text("TODAY").font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(theme.muted)
                Spacer()
                Text("\(store.doneCount)/\(store.habits.count)").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(theme.muted)
            }
            VStack(spacing: 6) {
                ForEach(Array(store.habits.enumerated()), id: \.element.id) { i, h in row(h, tints[i % tints.count]) }
            }

            // Mood
            HStack {
                Text("MOOD").font(.system(size: 10, weight: .bold)).tracking(1.5).foregroundStyle(theme.muted)
                Spacer()
                ForEach(1...5, id: \.self) { lvl in
                    Button { store.mood = lvl } label: {
                        let on = store.mood == lvl
                        Smiley(level: lvl, size: 30, fill: on ? moodColor(lvl) : theme.card,
                               stroke: on ? moodColor(lvl) : theme.muted.opacity(0.4), features: on ? .black : theme.muted)
                            .scaleEffect(on ? 1.12 : 1)
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 6)
                }
            }

            // Footer: reminders + setup
            HStack(spacing: 6) {
                Image(systemName: "bell.fill")
                Text(store.activeReminders.map(\.time.hm).joined(separator: " · ")).monospacedDigit()
                Spacer()
                Button { store.showSetup = true } label: {
                    Label("Setup", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(theme.muted)
        }
        .foregroundStyle(theme.text)
        .padding(16)
    }

    private func row(_ h: Habit, _ tint: Color) -> some View {
        let done = h.isDone
        let fg: Color = done ? .black : theme.text
        return HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(done ? .black : tint)
            Image(systemName: h.symbol).font(.system(size: 13, weight: .semibold)).frame(width: 18)
                .foregroundStyle(done ? .black.opacity(0.7) : tint)
            VStack(alignment: .leading, spacing: 0) {
                Text(h.title).font(.system(size: 14, weight: .bold, design: .rounded))
                if h.kind == .counter {
                    Text(h.counterText).font(.system(size: 11, weight: .medium)).monospacedDigit().opacity(0.7)
                } else if !h.detail.isEmpty {
                    Text(h.detail).font(.system(size: 11)).opacity(0.65)
                }
            }
            .foregroundStyle(fg)
            Spacer()
            switch h.kind {
            case .counter:
                HStack(spacing: 6) {
                    big("minus", tint, done) { store.adjust(h.id, -1) }
                    big("plus", tint, done) { store.adjust(h.id, 1) }
                }
            case .photo:
                PhotoButtons(habit: h, tint: done ? .black : tint, size: 30)
            case .check:
                EmptyView()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 50)
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 14).fill(done ? tint : theme.card)
                if h.kind == .counter && !done {   // partial fill for counters
                    GeometryReader { g in RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.22)).frame(width: g.size.width * h.fraction) }
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture { if h.kind == .check { store.toggle(h.id) } }
    }

    private func big(_ s: String, _ tint: Color, _ done: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 13, weight: .heavy))
                .frame(width: 30, height: 30)
                .background(Circle().fill(done ? .black.opacity(0.15) : tint.opacity(0.2)))
                .foregroundStyle(done ? .black : tint)
        }
        .buttonStyle(.plain)
    }
}
