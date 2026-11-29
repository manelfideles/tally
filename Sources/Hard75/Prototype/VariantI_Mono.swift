// PROTOTYPE — variant I "Mono". Delete when a design wins (see NOTES.md).
// The Watch feel without the neon: black/white only, SF Rounded, colour reserved for mood.
// Left: mood heatmap of squares + 2×2 stat tiles. Right: cards that fill with progress; done = solid check badge.
import SwiftUI

struct VariantI: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme

    var theme: Theme {
        let moods = [rgb(0xD9675A), rgb(0xE0A05E), rgb(0xD8C566), rgb(0x9CC27E), rgb(0x5FAE82)]
        return scheme == .dark
            ? Theme(bg: .black, pane: rgb(0x0E0E0F), card: rgb(0x1C1C1E), text: rgb(0xF5F5F7), muted: rgb(0x8E8E93), accent: rgb(0xF5F5F7), onAccent: .black, moods: moods, font: .rounded, radius: 12)
            : Theme(bg: .white, pane: rgb(0xF5F5F7), card: rgb(0xEBEBEE), text: rgb(0x1D1D1F), muted: rgb(0x86868B), accent: rgb(0x1D1D1F), onAccent: .white, moods: moods, font: .rounded, radius: 12)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("75 DAYS").font(theme.f(10, .bold)).tracking(1.6).foregroundStyle(theme.muted)
            DotGrid(theme: theme, columns: 10, dot: 12, spacing: 3.6, square: true)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                tile("\(store.streak)", "streak", flame: true)
                tile("\(store.completedDays)", "days down")
                tile("\(store.daysToGo)", "to go")
                tile(store.endDate.dayMonth, "finish")
            }

            if let r = store.nextReminder {
                HStack(spacing: 6) {
                    Image(systemName: "bell.fill").font(.system(size: 10))
                    Text(r.time.hm).font(theme.f(12, .bold)).monospacedDigit()
                    Text(r.label).font(theme.f(11)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }

            Spacer(minLength: 0)
            Button { store.showSetup = true } label: {
                Label("Setup", systemImage: "gearshape").font(theme.f(12, .semibold))
                    .frame(maxWidth: .infinity).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.card))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
    }

    private func tile(_ value: String, _ label: String, flame: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if flame { Image(systemName: "flame.fill").font(.system(size: 12)).foregroundStyle(rgb(0xE59A45)) }
                Text(value).font(theme.f(18, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(label).font(theme.f(10, .medium)).foregroundStyle(theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.card))
    }

    // MARK: right — today

    private var right: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: -2) {
                    Text("TODAY").font(theme.f(10, .bold)).tracking(1.6).foregroundStyle(theme.muted)
                    Text("Day \(store.day)").font(theme.f(26, .bold))
                }
                Spacer()
                Text("\(store.doneCount)").font(theme.f(26, .bold)) + Text(" / \(store.habits.count)").font(theme.f(15, .semibold)).foregroundColor(theme.muted)
            }

            VStack(spacing: 6) { ForEach(store.habits) { card($0) } }

            HStack {
                Text("Mood").font(theme.f(13, .semibold))
                Spacer()
                MoodPicker(theme: theme, size: 24, spacing: 2)
                    .padding(3)
                    .background(Capsule().fill(theme.card))
            }
        }
        .padding(14)
    }

    private func card(_ h: Habit) -> some View {
        HStack(spacing: 10) {
            ZStack {
                if h.isDone {
                    Circle().fill(theme.text)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(theme.bg)
                } else {
                    Circle().stroke(theme.muted.opacity(0.6), lineWidth: 1.5)
                }
            }
            .frame(width: 22, height: 22)

            VStack(alignment: .leading, spacing: 0) {
                Text(h.title).font(theme.f(14, .semibold))
                    .strikethrough(h.isDone, color: theme.muted).foregroundStyle(h.isDone ? theme.muted : theme.text)
                if h.kind == .counter {
                    Text(h.counterText).font(theme.f(11, .medium)).monospacedDigit().foregroundStyle(theme.muted)
                } else if !h.detail.isEmpty {
                    Text(h.detail).font(theme.f(11)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            Spacer()
            switch h.kind {
            case .counter:
                HStack(spacing: 6) {
                    step("minus") { store.adjust(h.id, -1) }
                    step("plus") { store.adjust(h.id, 1) }
                }
            case .photo: PhotoButtons(habit: h, theme: Theme(bg: theme.bg, pane: theme.pane, card: theme.bg.opacity(0.6), text: theme.text, muted: theme.muted, accent: theme.accent, onAccent: theme.onAccent, moods: theme.moods), size: 28)
            case .check: EmptyView()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12).fill(theme.card)
                GeometryReader { g in
                    RoundedRectangle(cornerRadius: 12).fill(theme.text.opacity(h.isDone ? 0.05 : 0.10)).frame(width: g.size.width * h.fraction)
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture { if h.kind == .check { store.toggle(h.id) } }
    }

    private func step(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 11, weight: .bold)).frame(width: 28, height: 28)
                .background(Circle().fill(theme.bg.opacity(0.6)))
        }
        .buttonStyle(.plain)
    }
}
