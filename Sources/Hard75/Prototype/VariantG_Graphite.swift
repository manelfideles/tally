// PROTOTYPE — variant G "Graphite". Delete when a design wins (see NOTES.md).
// F, refined: neutral graphite/stone, one calm green accent, muted mood colours.
// Left: streak, mood-tinted dots, days down/to go, dates, reminders. Right: rows that fill with today's progress.
import SwiftUI

struct VariantG: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme

    var theme: Theme {
        let moods = [rgb(0xC8645A), rgb(0xD39A5E), rgb(0xCDB862), rgb(0x8FB57A), rgb(0x4E9C6E)]
        return scheme == .dark
            ? Theme(bg: rgb(0x18181A), pane: rgb(0x111113), card: rgb(0x262629), text: rgb(0xECECEC), muted: rgb(0x8B8B91), accent: rgb(0x5DBB7E), onAccent: rgb(0x111111), moods: moods)
            : Theme(bg: rgb(0xFBFBF9), pane: rgb(0xF0EFEB), card: rgb(0xE8E7E2), text: rgb(0x1E1E20), muted: rgb(0x85858A), accent: rgb(0x2E8B57), onAccent: .white, moods: moods)
    }

    var body: some View {
        Group {
            if store.showSetup { SetupPanel(theme: theme) } else { split }
        }
        .foregroundStyle(theme.text)
        .background(theme.bg)
        .celebrationOverlay(theme)
    }

    private var split: some View {
        HStack(alignment: .top, spacing: 0) {
            left.frame(width: 190).frame(maxHeight: .infinity, alignment: .top).background(theme.pane)
            right.frame(width: 330)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: left — overall

    private var left: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "flame.fill").font(.system(size: 18)).foregroundStyle(rgb(0xE08A3C))
                    Text("\(store.streak)").font(.system(size: 34, weight: .bold))
                }
                Text("day streak").font(.system(size: 11, weight: .medium)).foregroundStyle(theme.muted)
            }

            VStack(alignment: .leading, spacing: 8) {
                DotGrid(theme: theme, columns: 10, dot: 11, spacing: 4.8)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(store.completedDays) days down").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(store.daysToGo) to go").font(.system(size: 12)).foregroundStyle(theme.muted)
                }
                Text("\(store.roughDays) rough days, still done.")
                    .font(.system(size: 10)).foregroundStyle(theme.muted)
            }

            VStack(spacing: 4) {
                line("Start", store.startDate.dayMonth)
                line("Finish", store.endDate.dayMonth)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("REMINDERS").font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(theme.muted)
                ForEach(store.activeReminders) { r in
                    HStack(spacing: 8) {
                        Text(r.time.hm).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        Text(r.label).font(.system(size: 11)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 0)
            Button { store.showSetup = true } label: {
                Label("Setup", systemImage: "slider.horizontal.3").font(.system(size: 12, weight: .medium)).foregroundStyle(theme.muted)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
    }

    private func line(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(theme.muted); Spacer(); Text(v).fontWeight(.semibold) }.font(.system(size: 11))
    }

    // MARK: right — today

    private var right: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Day \(store.day)").font(.system(size: 20, weight: .bold))
                Text(store.preset.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.muted)
                Spacer()
                Text("\(store.doneCount)/\(store.habits.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.card)
                    Capsule().fill(theme.accent).frame(width: max(5, g.size.width * store.todayFraction))
                }
            }
            .frame(height: 5)

            VStack(spacing: 6) { ForEach(store.habits) { row($0) } }

            HStack {
                Text("Mood").font(.system(size: 12, weight: .semibold))
                Spacer()
                MoodPicker(theme: theme, size: 22)
            }
            .padding(.top, 2)
        }
        .padding(16)
    }

    private func row(_ h: Habit) -> some View {
        HStack(spacing: 10) {
            Image(systemName: h.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17)).foregroundStyle(h.isDone ? theme.accent : theme.muted.opacity(0.7))
            VStack(alignment: .leading, spacing: 1) {
                Text(h.title).font(.system(size: 13, weight: .medium))
                    .strikethrough(h.isDone, color: theme.muted).foregroundStyle(h.isDone ? theme.muted : theme.text)
                if h.kind == .counter {
                    Text(h.counterText).font(.system(size: 10)).monospacedDigit().foregroundStyle(theme.muted)
                } else if !h.detail.isEmpty {
                    Text(h.detail).font(.system(size: 10)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            Spacer()
            switch h.kind {
            case .counter:
                HStack(spacing: 4) {
                    step("minus") { store.adjust(h.id, -1) }
                    step("plus") { store.adjust(h.id, 1) }
                }
            case .photo: PhotoButtons(habit: h, theme: theme, size: 26)
            case .check: EmptyView()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 9).fill(theme.card.opacity(0.45))
                GeometryReader { g in
                    RoundedRectangle(cornerRadius: 9).fill(theme.accent.opacity(h.isDone ? 0.10 : 0.16)).frame(width: g.size.width * h.fraction)
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture { if h.kind == .check { store.toggle(h.id) } }
    }

    private func step(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 10, weight: .bold)).frame(width: 26, height: 26)
                .background(Circle().fill(theme.card))
        }
        .buttonStyle(.plain)
    }
}
