// PROTOTYPE — variant H "Paper". Delete when a design wins (see NOTES.md).
// Editorial and warm: serif type, earthy mood colours, hairlines instead of cards.
// Left: big "days down" number, dots, mood legend. Right: mood first, then the list; a hairline under each row fills with progress.
import SwiftUI

struct VariantH: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme

    var theme: Theme {
        let moods = [rgb(0xA9493C), rgb(0xC5874A), rgb(0xC9AE62), rgb(0x8AA068), rgb(0x55805A)]
        return scheme == .dark
            ? Theme(bg: rgb(0x1F1C19), pane: rgb(0x181614), card: rgb(0x2C2824), text: rgb(0xEDE5D8), muted: rgb(0x9B907F), accent: rgb(0xD57A52), onAccent: rgb(0x1F1C19), moods: moods, font: .serif, radius: 4, field: .underline)
            : Theme(bg: rgb(0xF7F2E9), pane: rgb(0xEEE6D7), card: rgb(0xE6DDCC), text: rgb(0x2A2520), muted: rgb(0x8C8274), accent: rgb(0xB5532F), onAccent: rgb(0xF7F2E9), moods: moods, font: .serif, radius: 4, field: .underline)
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
            Rectangle().fill(theme.muted.opacity(0.3)).frame(width: 1)
            right.frame(width: 330)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: left — overall

    private var left: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(store.completedDays)").font(theme.f(46, .semibold))
                Text("days down").font(theme.f(13)).italic()
                Text("\(store.daysToGo) to go").font(theme.f(13)).italic().foregroundStyle(theme.muted)
            }

            DotGrid(theme: theme, columns: 10, dot: 10, spacing: 5.6)

            HStack(spacing: 6) {
                Text("rough").foregroundStyle(theme.muted)
                ForEach(1...5, id: \.self) { Circle().fill(theme.mood($0)).frame(width: 7, height: 7) }
                Text("great").foregroundStyle(theme.muted)
            }
            .font(theme.f(10)).italic()

            Rectangle().fill(theme.muted.opacity(0.3)).frame(height: 1)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "flame").font(.system(size: 12)).foregroundStyle(theme.accent)
                    Text("\(store.streak)-day streak").font(theme.f(13, .semibold))
                }
                Text("\(store.startDate.dayMonth) — \(store.endDate.dayMonth)").font(theme.f(12)).foregroundStyle(theme.muted)
            }

            Spacer(minLength: 0)
            Button { store.showSetup = true } label: {
                Text("Setup →").font(theme.f(12)).italic().foregroundStyle(theme.muted)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
    }

    // MARK: right — today

    private var right: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Day \(store.day)").font(theme.f(22, .semibold))
                Text(Date.now.dayMonth).font(theme.f(13)).italic().foregroundStyle(theme.muted)
                Spacer()
                Text("\(store.doneCount) of \(store.habits.count)").font(theme.f(13)).italic().foregroundStyle(theme.accent)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("How do you feel today?").font(theme.f(12)).italic().foregroundStyle(theme.muted)
                MoodPicker(theme: theme, size: 26, spacing: 10)
            }

            VStack(spacing: 10) { ForEach(store.habits) { row($0) } }

            if let r = store.nextReminder {
                HStack(spacing: 6) {
                    Image(systemName: "bell").font(.system(size: 10))
                    Text("Next: \(r.time.hm), \(r.label.lowercased())").italic()
                }
                .font(theme.f(11)).foregroundStyle(theme.muted)
            }
        }
        .padding(18)
    }

    private func row(_ h: Habit) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button { if h.kind == .check { store.toggle(h.id) } } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2).stroke(h.isDone ? theme.accent : theme.text.opacity(0.6), lineWidth: 1.2).frame(width: 15, height: 15)
                        if h.isDone { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent) }
                    }
                }
                .buttonStyle(.plain)

                Text(h.title).font(theme.f(14))
                    .strikethrough(h.isDone, color: theme.accent)
                    .foregroundStyle(h.isDone ? theme.muted : theme.text)
                Spacer()
                switch h.kind {
                case .counter:
                    HStack(spacing: 8) {
                        textButton("−") { store.adjust(h.id, -1) }
                        Text(h.counterText).font(theme.f(12)).italic().monospacedDigit()
                        textButton("+") { store.adjust(h.id, 1) }
                    }
                case .photo: PhotoButtons(habit: h, theme: theme, size: 24)
                case .check: Text(h.detail).font(theme.f(11)).italic().foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            // hairline = today's progress for this habit
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(theme.muted.opacity(0.22))
                    Rectangle().fill(theme.accent.opacity(h.isDone ? 0.5 : 1)).frame(width: g.size.width * h.fraction)
                }
            }
            .frame(height: 1.5)
        }
        .contentShape(Rectangle())
        .onTapGesture { if h.kind == .check { store.toggle(h.id) } }
    }

    private func textButton(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(s).font(theme.f(16)).frame(width: 22, height: 22)
                .overlay(Circle().stroke(theme.muted.opacity(0.5)))
        }
        .buttonStyle(.plain)
    }
}
