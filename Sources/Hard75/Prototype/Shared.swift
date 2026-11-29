// PROTOTYPE — building blocks shared by variants G/H/I. Each variant passes its own Theme.
import SwiftUI

// MARK: theme

enum FieldStyle { case filled, underline, outline }

struct Theme {
    var bg: Color
    var pane: Color
    var card: Color
    var text: Color
    var muted: Color
    var accent: Color
    var onAccent: Color
    var moods: [Color]           // 1 (awful) ... 5 (great), muted per design
    var font: Font.Design = .default
    var radius: CGFloat = 10
    var field: FieldStyle = .filled

    func mood(_ level: Int) -> Color { moods[max(1, min(5, level)) - 1] }
    func f(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: font) }
}

func rgb(_ hex: UInt32, _ a: Double = 1) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: a)
}

/// True while ImageRenderer draws snapshots: AppKit-backed controls (TextField, Menu) can't render there.
private struct StaticRenderKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var staticRender: Bool {
        get { self[StaticRenderKey.self] }
        set { self[StaticRenderKey.self] = newValue }
    }
}

// MARK: smiley faces

private struct Mouth: Shape {
    var curve: CGFloat   // -1 sad ... 1 happy
    func path(in r: CGRect) -> Path {
        var p = Path()
        let y = r.height * 0.64 - curve * r.height * 0.06
        p.move(to: CGPoint(x: r.width * 0.31, y: y))
        p.addQuadCurve(to: CGPoint(x: r.width * 0.69, y: y), control: CGPoint(x: r.width * 0.5, y: y + curve * r.height * 0.24))
        return p
    }
}

private struct Eyes: Shape {
    func path(in r: CGRect) -> Path {
        let d = r.width * 0.11
        var p = Path()
        p.addEllipse(in: CGRect(x: r.width * 0.34 - d / 2, y: r.height * 0.36, width: d, height: d * 1.25))
        p.addEllipse(in: CGRect(x: r.width * 0.66 - d / 2, y: r.height * 0.36, width: d, height: d * 1.25))
        return p
    }
}

struct Smiley: View {
    let level: Int
    var size: CGFloat = 26
    var fill: Color? = nil
    var stroke: Color = .clear
    var features: Color = .primary

    var body: some View {
        ZStack {
            if let fill { Circle().fill(fill) }
            Circle().stroke(stroke, lineWidth: max(1, size * 0.06))
            Eyes().fill(features)
            Mouth(curve: CGFloat(level - 3) / 2)
                .stroke(features, style: StrokeStyle(lineWidth: max(1.2, size * 0.075), lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

// MARK: 75-dot grid, tinted by the mood of each finished day

struct DotGrid: View {
    @EnvironmentObject var store: Store
    var theme: Theme
    var columns: Int
    var dot: CGFloat
    var spacing: CGFloat
    var square = false

    var body: some View {
        let rows = Int((Double(store.totalDays) / Double(columns)).rounded(.up))
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: spacing) {
                    ForEach(0..<columns, id: \.self) { c in
                        let n = r * columns + c + 1
                        if n <= store.totalDays { cell(n) }
                    }
                }
            }
        }
    }

    private var shape: AnyShape { square ? AnyShape(RoundedRectangle(cornerRadius: dot * 0.28)) : AnyShape(Circle()) }

    @ViewBuilder private func cell(_ n: Int) -> some View {
        let finished = n < store.day || (n == store.day && store.allDone)
        if finished {
            shape.fill(store.moodFor(day: n).map(theme.mood) ?? theme.text).frame(width: dot, height: dot)
        } else if n == store.day {
            ZStack {
                shape.stroke(theme.muted.opacity(0.5), lineWidth: 1)
                shape.fill(theme.text.opacity(0.85)).frame(width: dot * store.todayFraction, height: dot * store.todayFraction)
            }
            .frame(width: dot, height: dot)
        } else {
            shape.fill(theme.muted.opacity(0.18)).frame(width: dot, height: dot)
        }
    }
}

/// Five faces; the chosen one takes its mood colour (the same colour its dot gets).
struct MoodPicker: View {
    @EnvironmentObject var store: Store
    var theme: Theme
    var size: CGFloat = 22
    var spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...5, id: \.self) { lvl in
                let on = store.mood == lvl
                Button { store.mood = lvl } label: {
                    Smiley(level: lvl, size: size, fill: on ? theme.mood(lvl) : nil,
                           stroke: on ? theme.mood(lvl) : theme.muted.opacity(0.35), features: on ? theme.onAccent : theme.muted)
                        .padding(2)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: photo controls (webcam or upload)

struct PhotoButtons: View {
    @EnvironmentObject var store: Store
    let habit: Habit
    var theme: Theme
    var size: CGFloat = 26

    var body: some View {
        if let img = habit.photo {
            HStack(spacing: 6) {
                Image(nsImage: img).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 5))
                Button { store.clearPhoto(habit.id) } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: size * 0.4, weight: .bold))
                }
                .buttonStyle(.plain).foregroundStyle(theme.muted)
            }
        } else {
            HStack(spacing: 6) {
                circle("camera") { store.capturePhoto(habit.id) }
                circle("square.and.arrow.up") { store.uploadPhoto(habit.id) }
            }
        }
    }

    private func circle(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .background(Circle().fill(theme.card))
                .foregroundStyle(theme.text)
        }
        .buttonStyle(.plain)
    }
}

// MARK: celebration (confetti + badge)

struct Celebration: View {
    @EnvironmentObject var store: Store
    let start: Date
    var frozenAt: Double? = nil
    var theme: Theme

    var body: some View {
        Group {
            if let f = frozenAt { frame(f) } else { TimelineView(.animation) { ctx in frame(ctx.date.timeIntervalSince(start)) } }
        }
        .allowsHitTesting(false)
    }

    private func frame(_ t: Double) -> some View {
        let colors = theme.moods + [theme.accent, theme.text]
        let fadeOut = t > 2.6 ? max(0, 1 - (t - 2.6) / 0.5) : 1
        let pop = t < 0.45 ? easeOutBack(t / 0.45) : 1
        return ZStack {
            Canvas { ctx, size in
                for i in 0..<90 {
                    let a = (-90 + (rand(i, 1) - 0.5) * 150) * .pi / 180
                    let v = 260 + rand(i, 2) * 340
                    let x = size.width / 2 + cos(a) * v * t
                    let y = size.height * 0.42 + sin(a) * v * t + 520 * t * t
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .degrees(t * (200 + rand(i, 3) * 500)))
                    c.opacity = fadeOut
                    let rect = CGRect(x: -3, y: -5, width: 6, height: rand(i, 4) > 0.5 ? 10 : 6)
                    c.fill(rand(i, 5) > 0.7 ? Path(ellipseIn: rect) : Path(rect), with: .color(colors[i % colors.count]))
                }
            }
            VStack(spacing: 4) {
                Image(systemName: "flame.fill").font(.system(size: 30)).foregroundStyle(theme.accent)
                Text("Day \(store.day) complete").font(theme.f(17, .bold))
                Text("\(store.streak)-day streak").font(theme.f(12, .medium)).foregroundStyle(theme.muted)
            }
            .foregroundStyle(theme.text)
            .padding(.horizontal, 22).padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: theme.radius + 6).fill(theme.bg).shadow(color: .black.opacity(0.25), radius: 12, y: 4))
            .overlay(RoundedRectangle(cornerRadius: theme.radius + 6).stroke(theme.muted.opacity(0.25)))
            .scaleEffect(pop)
            .opacity(fadeOut)
        }
    }

    private func rand(_ i: Int, _ salt: Int) -> Double {
        var x = UInt64(i &* 2654435761 &+ salt &* 40503) ^ 0x9E3779B97F4A7C15
        x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }
    private func easeOutBack(_ x: Double) -> Double { let c1 = 1.70158, c3 = c1 + 1; return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2) }
}

extension View {
    func celebrationOverlay(_ theme: Theme) -> some View { modifier(CelebrationOverlay(theme: theme)) }
}

private struct CelebrationOverlay: ViewModifier {
    @EnvironmentObject var store: Store
    var theme: Theme
    func body(content: Content) -> some View {
        content.overlay {
            if let f = store.frozenCelebration { Celebration(start: .now, frozenAt: f, theme: theme) }
            else if let t = store.celebrateAt { Celebration(start: t, theme: theme) }
        }
    }
}

// MARK: setup — two panes, no scrolling, big targets

struct SetupPanel: View {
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
                        .background(RoundedRectangle(cornerRadius: theme.radius).fill(theme.accent))
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: 18) {
                // Left: program, dates, reminders
                VStack(alignment: .leading, spacing: 16) {
                    section("Program") {
                        dropdown(store.preset.rawValue, Preset.allCases.map(\.rawValue)) { name in
                            store.preset = Preset(rawValue: name) ?? .custom
                        }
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
                        }
                    }
                    section("Reminders") {
                        VStack(spacing: 6) {
                            ForEach($store.reminders) { $r in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 8) {
                                        Button { r.isOn.toggle() } label: {
                                            Image(systemName: r.isOn ? "bell.fill" : "bell.slash")
                                                .font(.system(size: 13)).frame(width: 30, height: 30)
                                                .foregroundStyle(r.isOn ? theme.accent : theme.muted)
                                        }.buttonStyle(.plain)
                                        stepper(r.time.hm, width: 52) { store.shiftReminder(r.id, minutes: $0 * 15) }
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

                // Right: habits
                VStack(alignment: .leading, spacing: 8) {
                    if store.preset == .hard75 {
                        section("Habits · fixed rules") {
                            VStack(spacing: 0) {
                                ForEach(store.hardHabits) { h in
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

    // MARK: controls (sized for easy clicking, styled per theme)

    private func box<C: View>(width: CGFloat? = nil, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(.horizontal, 10)
            .frame(width: width, height: 32)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .background {
                switch theme.field {
                case .filled: RoundedRectangle(cornerRadius: theme.radius).fill(theme.card)
                case .outline: RoundedRectangle(cornerRadius: theme.radius).stroke(theme.muted.opacity(0.4))
                case .underline: VStack { Spacer(); Rectangle().fill(theme.muted.opacity(0.5)).frame(height: 1) }
                }
            }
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
        .background {
            switch theme.field {
            case .filled: RoundedRectangle(cornerRadius: theme.radius).fill(theme.card)
            case .outline: RoundedRectangle(cornerRadius: theme.radius).stroke(theme.muted.opacity(0.4))
            case .underline: VStack { Spacer(); Rectangle().fill(theme.muted.opacity(0.5)).frame(height: 1) }
            }
        }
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
                .background(RoundedRectangle(cornerRadius: theme.radius).stroke(theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
