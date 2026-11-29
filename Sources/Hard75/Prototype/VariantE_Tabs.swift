// PROTOTYPE — variant E "Tabs". Delete when a design wins (see NOTES.md).
// Three tabs: Today (B's big contrast tiles, no rings), Journey (75 dots tinted by mood + stats), Setup.
import SwiftUI

struct VariantE: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme
    @State var tab: Int

    init(tab: Int = 0) { _tab = State(initialValue: tab) }

    var theme: Theme {
        scheme == .dark
            ? Theme(bg: rgb(0x0B0B0D), card: rgb(0x1C1C1E), text: .white, muted: rgb(0x8E8E93), accent: rgb(0xFF6A1A), onAccent: .white)
            : Theme(bg: .white, card: rgb(0xF2F2F7), text: rgb(0x111111), muted: rgb(0x6C6C70), accent: rgb(0xF0501E), onAccent: .white)
    }
    private let fire = [rgb(0xFF3B30), rgb(0xFF9500)]

    var body: some View {
        VStack(spacing: 0) {
            tabBar.padding([.horizontal, .top], 14)
            switch tab {
            case 1: journey
            case 2: SetupPanel(theme: theme, showDone: false)
            default: today
            }
        }
        .foregroundStyle(theme.text)
        .frame(width: 340)
        .background(theme.bg)
        .celebrationOverlay(theme)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(["Today", "Journey", "Setup"].enumerated()), id: \.offset) { i, t in
                Button { tab = i } label: {
                    Text(t).font(.system(size: 12, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(Capsule().fill(tab == i ? theme.text : .clear))
                        .foregroundStyle(tab == i ? theme.bg : theme.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(theme.card))
    }

    // MARK: Today

    private var today: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: -4) {
                    Text("DAY").font(.system(size: 10, weight: .heavy)).tracking(2).foregroundStyle(theme.muted)
                    Text("\(store.day)").font(.system(size: 40, weight: .heavy, design: .rounded))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    HStack(spacing: 3) { Image(systemName: "flame.fill").foregroundStyle(fire[1]); Text("\(store.streak)").font(.system(size: 22, weight: .heavy, design: .rounded)) }
                    Text("day streak").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.muted)
                }
            }

            // Segmented "today" bar: one segment per habit
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 3) {
                    ForEach(store.habits) { h in
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(theme.card)
                                Capsule().fill(LinearGradient(colors: fire, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: g.size.width * h.fraction)
                            }
                        }
                        .frame(height: 6)
                    }
                }
                Text("\(store.doneCount) of \(store.habits.count) done today").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.muted)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(store.habits) { tile($0) }
            }

            moodCard
        }
        .padding(14)
    }

    private func tile(_ h: Habit) -> some View {
        let done = h.isDone
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: h.symbol).font(.system(size: 16, weight: .bold))
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 18, weight: .semibold)).opacity(done ? 1 : 0.4)
            }
            Spacer(minLength: 0)
            Text(h.title).font(.system(size: 13, weight: .heavy, design: .rounded)).lineLimit(1)
            switch h.kind {
            case .counter:
                HStack(spacing: 0) {
                    step("minus") { store.adjust(h.id, -1) }
                    Text("\(fmt(h.progress))/\(fmt(h.goal)) \(h.unit)").font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .frame(maxWidth: .infinity).lineLimit(1).minimumScaleFactor(0.7)
                    step("plus") { store.adjust(h.id, 1) }
                }
            case .photo:
                PhotoButtons(habit: h, tint: done ? .white : theme.accent, size: 24)
            case .check:
                Text(done ? "Done" : (h.detail.isEmpty ? "Tap to check" : h.detail)).font(.system(size: 10, weight: .medium)).opacity(0.75).lineLimit(1)
            }
        }
        .foregroundStyle(done ? .white : theme.text)
        .padding(10)
        .frame(height: 104)
        .background(
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 16).fill(theme.card)
                if done {
                    RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: fire, startPoint: .bottomLeading, endPoint: .topTrailing))
                } else if h.kind == .counter {
                    GeometryReader { g in
                        VStack { Spacer(minLength: 0); Rectangle().fill(fire[1].opacity(0.28)).frame(height: g.size.height * h.fraction) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture { if h.kind == .check { store.toggle(h.id) } }
    }

    private func step(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 11, weight: .heavy)).frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    private var moodCard: some View {
        HStack(spacing: 0) {
            Text("How do you feel?").font(.system(size: 12, weight: .bold, design: .rounded))
            Spacer()
            ForEach(1...5, id: \.self) { lvl in
                let on = store.mood == lvl
                Button { store.mood = lvl } label: {
                    Smiley(level: lvl, size: on ? 30 : 24, fill: on ? moodColor(lvl) : nil,
                           stroke: on ? moodColor(lvl) : theme.muted.opacity(0.6), features: on ? .black : theme.muted)
                        .frame(width: 34, height: 32)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 16).fill(theme.card))
    }

    // MARK: Journey

    private var journey: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                stat("\(store.completedDays)", "days down")
                stat("\(store.daysToGo)", "to go")
                stat("\(store.streak)", "streak", icon: "flame.fill")
            }

            VStack(alignment: .leading, spacing: 8) {
                DotGrid(columns: 15, dot: 15, spacing: 5.5, done: theme.muted, empty: theme.card, today: fire[1], moodTint: true)
                HStack(spacing: 8) {
                    Text("Dot colour = mood").foregroundStyle(theme.muted)
                    Spacer()
                    ForEach(1...5, id: \.self) { Circle().fill(moodColor($0)).frame(width: 7, height: 7) }
                }
                .font(.system(size: 10))
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16).fill(theme.card.opacity(scheme == .dark ? 0.5 : 0.6)))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("START").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(theme.muted)
                    Text(store.startDate.dayMonth).font(.system(size: 15, weight: .bold, design: .rounded))
                }
                Spacer()
                Image(systemName: "arrow.right").foregroundStyle(theme.muted)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("FINISH").font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(theme.muted)
                    Text(store.endDate.dayMonth).font(.system(size: 15, weight: .bold, design: .rounded))
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "bell.fill").foregroundStyle(theme.accent)
                ForEach(store.activeReminders) { r in
                    Text(r.time.hm).font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.card))
                }
                Spacer()
            }
        }
        .padding(14)
    }

    private func stat(_ value: String, _ label: String, icon: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if let icon { Image(systemName: icon).font(.system(size: 14)).foregroundStyle(fire[1]) }
                Text(value).font(.system(size: 24, weight: .heavy, design: .rounded))
            }
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(theme.card))
    }
}
