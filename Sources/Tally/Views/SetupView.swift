import SwiftUI

/// Setup: two panes, no scrolling, big click targets.
struct SetupView: View {
    @EnvironmentObject var store: Store
    @Environment(\.staticRender) var isStatic
    var theme: Theme
    var width: CGFloat = 600

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Setup").font(theme.f(20, .bold))
                Spacer()
                Button { store.showSetup = false } label: {
                    Text("Done").font(theme.f(13, .semibold)).foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 18).frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.accent))
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 16) {
                    section("Program") {
                        dropdown(store.preset.rawValue, Preset.allCases.map(\.rawValue)) { store.requestProgram(Preset(rawValue: $0) ?? .custom) }
                    }
                    section("Challenge") {
                        VStack(spacing: 6) {
                            HStack {
                                Text("Start").foregroundStyle(theme.muted)
                                Spacer()
                                stepper(store.startDate.dayMonth, width: 64) { store.shiftStart($0) }
                            }
                            HStack {
                                Text("Finish").foregroundStyle(theme.muted)
                                Spacer()
                                Text("\(store.endDate.dayMonth) · \(store.totalDays) days").font(theme.f(13, .semibold))
                            }
                            Button { store.requestStartOver() } label: {
                                Label("Start over", systemImage: "arrow.counterclockwise")
                                    .font(theme.f(13, .semibold)).foregroundStyle(theme.danger)
                                    .frame(maxWidth: .infinity, minHeight: 32)
                                    .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.danger.opacity(0.5)))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                    }
                    section("Reminders") {
                        VStack(spacing: 6) {
                            alertsHint
                            ForEach($store.reminders) { $r in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Button { r.isOn.toggle() } label: {
                                            Image(systemName: r.isOn ? "bell.fill" : "bell.slash")
                                                .font(.system(size: 13)).frame(width: 30, height: 30)
                                                .foregroundStyle(r.isOn ? theme.accent : theme.muted)
                                        }.buttonStyle(.plain)
                                        stepper(r.timeText, width: 52) { store.shiftReminder(r.id, minutes: $0 * 15) }
                                        Spacer()
                                        remove { store.removeReminder(r.id) }
                                    }
                                    textField($r.label, "Label").padding(.leading, 38)
                                }
                                .opacity(r.isOn ? 1 : 0.55)
                            }
                            addButton("Add reminder") { store.addReminder() }
                        }
                    }
                }
                .frame(width: 200)

                VStack(alignment: .leading, spacing: 8) {
                    if store.preset == .hard75 {
                        section("Habits · fixed rules") {
                            VStack(spacing: 0) {
                                ForEach(Habit.hard75) { h in
                                    HStack {
                                        Text(h.title).font(theme.f(13, .medium))
                                        Spacer()
                                        Text(h.kind == .counter ? "\(fmt(h.goal)) \(h.unit)" : h.kind.rawValue).foregroundStyle(theme.muted)
                                    }
                                    .frame(height: 34)
                                    Rectangle().fill(theme.muted.opacity(0.2)).frame(height: 1)
                                }
                            }
                            Label("Choose Custom in Program to edit habits.", systemImage: "lock.fill")
                                .font(theme.f(11)).foregroundStyle(theme.muted).padding(.top, 4)
                        }
                    } else {
                        section("Habits") {
                            VStack(spacing: 6) {
                                ForEach($store.customHabits) { $h in habitEditor($h) }
                                addButton("Add habit") { store.addHabit() }
                            }
                        }
                    }
                    // In the right column: it is the shorter one, so this row and its hints add no height.
                    section("General") { LoginItemRow(theme: theme) }
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
            }

            Label("Everything stays on this Mac. No account, no cloud.", systemImage: "lock.shield")
                .font(theme.f(11)).foregroundStyle(theme.muted)
        }
        .font(theme.f(13))
        .foregroundStyle(theme.text)
        .padding(18)
        .frame(width: width)
        .onAppear { store.refreshAlertStatus() }
    }

    /// Shown only when alerts can not work, so the normal state adds no height.
    @ViewBuilder private var alertsHint: some View {
        switch store.alertStatus {
        case .denied:
            VStack(alignment: .leading, spacing: 4) {
                Label("Alerts are off for Tally.", systemImage: "bell.slash")
                    .font(theme.f(11)).foregroundStyle(theme.muted)
                outlineButton("Open Settings") { ReminderAlerts.openSystemSettings() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .unbundled:
            Text("Install Tally.app (make install) to get reminder alerts.")
                .font(theme.f(11)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .unknown, .notDetermined, .authorized:
            EmptyView()
        }
    }

    private func outlineButton(_ title: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(title).font(theme.f(13, .semibold)).foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.accent.opacity(0.5)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(theme.f(10, .semibold)).tracking(1.4).foregroundStyle(theme.muted)
            c()
        }
    }

    private func habitEditor(_ h: Binding<Habit>) -> some View {
        let v = h.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                textField(h.title, "Habit name")
                dropdown(v.kind.rawValue, HabitKind.allCases.map(\.rawValue), width: 104) { name in
                    let k = HabitKind(rawValue: name) ?? .check
                    h.wrappedValue.kind = k
                    if k == .counter && h.wrappedValue.goal <= 1 { h.wrappedValue.goal = 10; h.wrappedValue.unit = "min" }
                    if k != .counter { h.wrappedValue.goal = 1 }
                }
                remove { store.removeHabit(v.id) }
            }
            if v.kind == .counter {
                HStack(spacing: 8) {
                    Text("Goal").foregroundStyle(theme.muted)
                    stepper(fmt(v.goal), width: 44) { s in h.wrappedValue.goal = max(v.step, v.goal + Double(s) * v.step) }
                    dropdown(v.unit, unitChoices, width: 70) { h.wrappedValue.unit = $0 }
                    dropdown("+\(fmt(v.step))", stepChoices.map { "+\(fmt($0))" }, width: 70) { s in
                        h.wrappedValue.step = Double(s.dropFirst()) ?? 1
                    }
                }
                .font(theme.f(12))
            }
        }
    }

    // MARK: controls

    private func fieldBackground() -> some View {
        Group {
            switch theme.field {
            case .filled: RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.card)
            case .outline: RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.muted.opacity(0.4))
            case .underline: VStack { Spacer(); Rectangle().fill(theme.muted.opacity(0.5)).frame(height: 1) }
            }
        }
    }

    private func box<C: View>(width: CGFloat? = nil, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(.horizontal, 10)
            .frame(width: width, height: 32)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .background(fieldBackground())
    }

    @ViewBuilder private func textField(_ t: Binding<String>, _ placeholder: String) -> some View {
        box {
            if isStatic { Text(t.wrappedValue.isEmpty ? placeholder : t.wrappedValue) }
            else { TextField(placeholder, text: t).textFieldStyle(.plain) }
        }
    }

    private func dropdown(_ current: String, _ options: [String], width: CGFloat? = nil, _ pick: @escaping (String) -> Void) -> some View {
        let label = box(width: width) {
            HStack {
                Text(current).lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.muted)
            }
        }
        return Group {
            if isStatic { label } else {
                Menu { ForEach(options, id: \.self) { o in Button(o) { pick(o) } } } label: { label }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
    }

    private func stepper(_ value: String, width: CGFloat, _ step: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 0) {
            stepButton("minus") { step(-1) }
            Text(value).font(theme.f(13, .semibold)).monospacedDigit().frame(width: width)
            stepButton("plus") { step(1) }
        }
        .frame(height: 32)
        .background(fieldBackground())
    }

    private func stepButton(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: s).font(.system(size: 11, weight: .bold)).frame(width: 30, height: 32).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(theme.text)
    }

    private func remove(_ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 30, height: 30)
                .foregroundStyle(theme.muted).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addButton(_ title: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Label(title, systemImage: "plus").font(theme.f(13, .semibold)).foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
