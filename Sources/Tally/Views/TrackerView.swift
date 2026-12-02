import SwiftUI

/// The popover: overall progress on the left, the selected day on the right.
/// Tap any past square (or use ‹ › / arrow keys) to open that day and fix its logs.
struct TrackerView: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme
    var theme: Theme { .graphite(scheme) }

    var body: some View {
        Group {
            if store.showSetup { SetupView(theme: theme) } else { split }
        }
        .foregroundStyle(theme.text)
        .background(theme.bg)
        .overlay { if let c = store.pendingConfirm { ConfirmCard(pending: c, theme: theme) } }
        .overlay { if let id = store.cameraHabit { CameraView(habitID: id, theme: theme) } }
        .celebrationOverlay(theme)
        .onDisappear { store.cancelCamera(); store.closePhoto() }
        .onChange(of: store.showSetup) { _, on in if on { store.closePhoto() } }
    }

    private var split: some View {
        HStack(alignment: .top, spacing: 0) {
            left.frame(width: 190).frame(maxHeight: .infinity, alignment: .top).background(theme.pane)
            right.frame(width: 330)
                .overlay { if let v = store.viewedPhoto { PhotoViewer(ref: v, theme: theme) } }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: left — the whole challenge

    private var left: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "flame.fill").font(.system(size: 18)).foregroundStyle(theme.flame)
                    Text("\(store.streak)").font(.system(size: 34, weight: .bold))
                }
                Text("day streak").font(.system(size: 11, weight: .medium)).foregroundStyle(theme.muted)
            }

            VStack(alignment: .leading, spacing: 8) {
                DayGrid(theme: theme)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(store.completedDays) days down").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(store.daysToGo) to go").font(.system(size: 12)).foregroundStyle(theme.muted)
                }
                if let first = store.openDays.first {
                    Button { store.select(first) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil.circle.fill")
                            Text(store.openDays.count == 1 ? "1 day to finish logging" : "\(store.openDays.count) days to finish logging")
                        }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.flame)
                    }
                    .buttonStyle(.plain)
                }
                Text("\(store.roughDays) rough days, still done.").font(.system(size: 10)).foregroundStyle(theme.muted)
            }

            VStack(spacing: 4) {
                line("Start", store.startDate.dayMonth)
                line("Finish", store.endDate.dayMonth)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("REMINDERS").font(.system(size: 9, weight: .semibold)).tracking(1.4).foregroundStyle(theme.muted)
                ForEach(store.activeReminders) { r in
                    HStack(spacing: 8) {
                        Text(r.timeText).font(.system(size: 11, weight: .semibold)).monospacedDigit()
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

    // MARK: right — the selected day

    private var right: some View {
        let day = store.selectedDay
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                navButton("chevron.left", enabled: day > 1) { store.select(day - 1) }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Day \(day)").font(.system(size: 20, weight: .bold))
                    Text(store.isViewingToday ? "Today · \(store.date(of: day).dayMonth)" : store.date(of: day).weekdayDayMonth)
                        .font(.system(size: 11)).foregroundStyle(theme.muted)
                }
                navButton("chevron.right", enabled: day < store.today) { store.select(day + 1) }
                Spacer()
                if !store.isViewingToday {
                    Button { store.select(store.today) } label: {
                        Text("Today").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Capsule().stroke(theme.accent.opacity(0.6)))
                    }
                    .buttonStyle(.plain)
                }
                Text("\(store.doneCount(day))/\(store.habits.count)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            }

            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.card)
                    Capsule().fill(theme.accent).frame(width: max(5, g.size.width * store.fraction(day)))
                }
            }
            .frame(height: 5)

            if !store.isViewingToday {
                Label(store.isComplete(day) ? "Past day, fully logged." : "Past day. Finish the logs to count it.",
                      systemImage: store.isComplete(day) ? "checkmark.seal" : "clock.arrow.circlepath")
                    .font(.system(size: 11)).foregroundStyle(store.isComplete(day) ? theme.muted : theme.flame)
            }

            VStack(spacing: 6) { ForEach(store.entries) { row($0) } }

            HStack {
                Text("Mood").font(.system(size: 12, weight: .semibold))
                Spacer()
                MoodPicker(theme: theme, size: 22)
            }
            .padding(.top, 2)
        }
        .padding(16)
    }

    private func navButton(_ s: String, enabled: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 11, weight: .bold)).frame(width: 24, height: 24)
                .background(Circle().fill(theme.card.opacity(enabled ? 1 : 0.4)))
                .foregroundStyle(enabled ? theme.text : theme.muted.opacity(0.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func row(_ e: HabitEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: e.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17)).foregroundStyle(e.isDone ? theme.accent : theme.muted.opacity(0.7))
            VStack(alignment: .leading, spacing: 1) {
                Text(e.habit.title).font(.system(size: 13, weight: .medium))
                    .strikethrough(e.isDone, color: theme.muted).foregroundStyle(e.isDone ? theme.muted : theme.text)
                if e.habit.kind == .counter {
                    Text(e.counterText).font(.system(size: 10)).monospacedDigit().foregroundStyle(theme.muted)
                } else if !e.habit.detail.isEmpty {
                    Text(e.habit.detail).font(.system(size: 10)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            Spacer()
            switch e.habit.kind {
            case .counter:
                HStack(spacing: 4) {
                    step("minus") { store.adjust(e.id, -1) }
                    step("plus") { store.adjust(e.id, 1) }
                }
            case .photo: PhotoButtons(entry: e, theme: theme, size: 26)
            case .check: EmptyView()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.card.opacity(0.45))
                GeometryReader { g in
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.accent.opacity(e.isDone ? 0.12 : 0.2)).frame(width: g.size.width * e.fraction)
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture { if e.habit.kind == .check { store.toggle(e.id) } }
    }

    private func step(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: 10, weight: .bold)).frame(width: 26, height: 26)
                .background(Circle().fill(theme.card))
        }
        .buttonStyle(.plain)
    }
}
