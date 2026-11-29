// PROTOTYPE — variant F "Two-pane". Delete when a design wins (see NOTES.md).
// Wider popover. Left: the journey (streak, compact 75 dots, dates, reminders).
// Right: A's plain checklist (checkbox / −+ counters) and a mood track.
import SwiftUI

struct VariantF: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme

    var theme: Theme {
        scheme == .dark
            ? Theme(bg: rgb(0x161618), card: rgb(0x222225), text: rgb(0xF2F2F2), muted: rgb(0x8A8A90), accent: rgb(0x32D74B), onAccent: .black)
            : Theme(bg: rgb(0xFAFAF8), card: rgb(0xEFEEEA), text: rgb(0x1C1C1E), muted: rgb(0x8A8A8E), accent: rgb(0x2FA84F), onAccent: .white)
    }
    private var pane: Color { scheme == .dark ? rgb(0x0E0E10) : rgb(0xEFEEEA) }

    var body: some View {
        Group {
            if store.showSetup { SetupPanel(theme: theme).frame(width: 460) } else { split }
        }
        .foregroundStyle(theme.text)
        .background(theme.bg)
        .celebrationOverlay(theme)
    }

    private var split: some View {
        HStack(alignment: .top, spacing: 0) {
            left.frame(width: 168).frame(maxHeight: .infinity, alignment: .top).background(pane)
            right.frame(width: 300)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: left — the journey

    private var left: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "flame.fill").font(.system(size: 22)).foregroundStyle(LinearGradient(colors: [rgb(0xFFD60A), rgb(0xFF6A1A)], startPoint: .top, endPoint: .bottom))
                    Text("\(store.streak)").font(.system(size: 38, weight: .heavy, design: .rounded))
                }
                Text("day streak").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.muted)
            }

            VStack(alignment: .leading, spacing: 7) {
                DotGrid(columns: 10, dot: 9, spacing: 4.6, done: theme.accent, empty: theme.muted.opacity(0.22), today: rgb(0xFF9F0A))
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(store.completedDays) days down").font(.system(size: 12, weight: .bold))
                    Text("\(store.daysToGo) to go").font(.system(size: 12)).foregroundStyle(theme.muted)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                dateLine("Start", store.startDate.dayMonth)
                dateLine("Finish", store.endDate.dayMonth)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("REMINDERS").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(theme.muted)
                ForEach(store.activeReminders) { r in
                    HStack(spacing: 6) {
                        Text(r.time.hm).font(.system(size: 11, weight: .bold)).monospacedDigit()
                        Text(r.label).font(.system(size: 11)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)

            Button { store.showSetup = true } label: {
                Label("Setup", systemImage: "slider.horizontal.3").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.muted)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
    }

    private func dateLine(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(theme.muted)
            Spacer()
            Text(v).fontWeight(.semibold)
        }
        .font(.system(size: 11))
    }

    // MARK: right — today

    private var right: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Day \(store.day)").font(.system(size: 20, weight: .bold))
                Text(store.preset.rawValue).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.muted)
                Spacer()
                Text("\(store.doneCount)/\(store.habits.count)").font(.system(size: 13, weight: .bold)).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.card)
                    Capsule().fill(theme.accent).frame(width: max(6, g.size.width * store.todayFraction))
                }
            }
            .frame(height: 6)

            VStack(spacing: 11) { ForEach(store.habits) { row($0) } }
                .padding(.top, 2)

            Divider().overlay(theme.card)

            moodTrack
        }
        .padding(16)
    }

    private func row(_ h: Habit) -> some View {
        HStack(spacing: 10) {
            Button { h.kind == .check ? store.toggle(h.id) : () } label: {
                Image(systemName: h.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18)).foregroundStyle(h.isDone ? theme.accent : theme.muted)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(h.title).font(.system(size: 13, weight: .medium))
                    .strikethrough(h.isDone).foregroundStyle(h.isDone ? theme.muted : theme.text)
                if h.kind == .counter {
                    Text(h.unit).font(.system(size: 10)).foregroundStyle(theme.muted)
                } else if !h.detail.isEmpty {
                    Text(h.detail).font(.system(size: 10)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            Spacer()
            switch h.kind {
            case .counter:
                HStack(spacing: 6) {
                    step("minus") { store.adjust(h.id, -1) }
                    Text("\(fmt(h.progress))/\(fmt(h.goal))").font(.system(size: 12, weight: .medium)).monospacedDigit().frame(minWidth: 52)
                    step("plus") { store.adjust(h.id, 1) }
                }
            case .photo:
                PhotoButtons(habit: h, tint: theme.text, size: 22)
            case .check:
                Image(systemName: h.symbol).font(.system(size: 11)).foregroundStyle(theme.muted.opacity(0.7))
            }
        }
    }

    private func step(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20)
                .background(Circle().fill(theme.card))
        }
        .buttonStyle(.plain)
    }

    /// Faces sit on one track; the chosen face gets its mood colour.
    private var moodTrack: some View {
        HStack {
            Text("Mood").font(.system(size: 12, weight: .semibold))
            Spacer()
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { lvl in
                    let on = store.mood == lvl
                    Button { store.mood = lvl } label: {
                        Smiley(level: lvl, size: 20, fill: on ? moodColor(lvl) : nil, stroke: on ? moodColor(lvl) : .clear, features: on ? .black : theme.muted)
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Capsule().fill(theme.card))
        }
    }
}
