// PROTOTYPE — building blocks shared by variants D/E/F. Each variant passes its own Theme.
import SwiftUI

// MARK: theme

struct Theme {
    var bg: Color
    var card: Color
    var text: Color
    var muted: Color
    var accent: Color
    var onAccent: Color
    var serif = false
}

func rgb(_ hex: UInt32, _ a: Double = 1) -> Color {
    Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: a)
}

/// Mood scale colours, 1 (awful) ... 5 (great).
let moodColors: [Color] = [rgb(0xFF453A), rgb(0xFF9F0A), rgb(0xFFD60A), rgb(0x9BD84A), rgb(0x30D158)]
func moodColor(_ level: Int) -> Color { moodColors[max(1, min(5, level)) - 1] }

/// True while ImageRenderer draws snapshots: AppKit-backed controls (TextField, DatePicker, ScrollView) can't render there.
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
    var stroke: Color = .primary
    var features: Color = .primary

    var body: some View {
        ZStack {
            if let fill { Circle().fill(fill) }
            Circle().stroke(stroke, lineWidth: max(1, size * 0.07))
            Eyes().fill(features)
            Mouth(curve: CGFloat(level - 3) / 2)
                .stroke(features, style: StrokeStyle(lineWidth: max(1.2, size * 0.075), lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

// MARK: 75-dot grid

struct DotGrid: View {
    @EnvironmentObject var store: Store
    var columns: Int
    var dot: CGFloat
    var spacing: CGFloat
    var done: Color
    var empty: Color
    var today: Color
    var moodTint = false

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

    @ViewBuilder private func cell(_ n: Int) -> some View {
        let isPast = n < store.day || (n == store.day && store.allDone)
        if isPast {
            Circle().fill(moodTint ? (store.moodFor(day: n).map(moodColor) ?? done) : done).frame(width: dot, height: dot)
        } else if n == store.day {
            ZStack {
                Circle().stroke(empty, lineWidth: max(1, dot * 0.14))
                Circle().trim(from: 0, to: store.todayFraction)
                    .stroke(today, style: StrokeStyle(lineWidth: max(1.5, dot * 0.24), lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: dot, height: dot)
        } else {
            Circle().fill(empty).frame(width: dot, height: dot)
        }
    }
}

// MARK: photo controls (webcam or upload)

struct PhotoButtons: View {
    @EnvironmentObject var store: Store
    let habit: Habit
    var tint: Color
    var size: CGFloat = 26

    var body: some View {
        if let img = habit.photo {
            HStack(spacing: 6) {
                Image(nsImage: img).resizable().scaledToFill()
                    .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 6))
                Button { store.clearPhoto(habit.id) } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: size * 0.4, weight: .bold))
                }
                .buttonStyle(.plain).foregroundStyle(tint)
            }
        } else {
            HStack(spacing: 6) {
                circle("camera.fill") { store.capturePhoto(habit.id) }
                circle("square.and.arrow.up") { store.uploadPhoto(habit.id) }
            }
        }
    }

    private func circle(_ s: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: s).font(.system(size: size * 0.42, weight: .bold))
                .frame(width: size, height: size)
                .background(Circle().fill(tint.opacity(0.18)))
                .foregroundStyle(tint)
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
    var colors: [Color] = moodColors + [rgb(0x0A84FF), rgb(0xBF5AF2)]

    var body: some View {
        Group {
            if let f = frozenAt { frame(f) } else { TimelineView(.animation) { ctx in frame(ctx.date.timeIntervalSince(start)) } }
        }
        .allowsHitTesting(false)
    }

    private func frame(_ t: Double) -> some View {
        let fadeOut = t > 2.6 ? max(0, 1 - (t - 2.6) / 0.5) : 1
        let pop = t < 0.45 ? easeOutBack(t / 0.45) : 1
        return ZStack {
            Canvas { ctx, size in
                for i in 0..<90 {
                    let a = (-90 + (rand(i, 1) - 0.5) * 150) * .pi / 180
                    let v = 260 + rand(i, 2) * 340
                    let x = size.width / 2 + cos(a) * v * t
                    let y = size.height * 0.42 + sin(a) * v * t + 520 * t * t
                    let spin = Angle.degrees(t * (200 + rand(i, 3) * 500))
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: spin)
                    c.opacity = fadeOut
                    let rect = CGRect(x: -3, y: -5, width: 6, height: rand(i, 4) > 0.5 ? 10 : 6)
                    c.fill(rand(i, 5) > 0.7 ? Path(ellipseIn: rect) : Path(rect), with: .color(colors[i % colors.count]))
                }
            }
            VStack(spacing: 4) {
                Image(systemName: "flame.fill").font(.system(size: 34)).foregroundStyle(LinearGradient(colors: [rgb(0xFFD60A), rgb(0xFF453A)], startPoint: .top, endPoint: .bottom))
                Text("Day \(store.day) complete").font(.system(size: 17, weight: .heavy, design: theme.serif ? .serif : .rounded))
                Text("\(store.streak)-day streak").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.muted)
            }
            .foregroundStyle(theme.text)
            .padding(.horizontal, 22).padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 18).fill(theme.card).shadow(color: .black.opacity(0.25), radius: 12, y: 4))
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
        content.overlay { if let t = store.celebrateAt { Celebration(start: t, theme: theme) } }
    }
}

// MARK: setup panel (program preset, habits, reminders, dates)

struct SetupPanel: View {
    @EnvironmentObject var store: Store
    @Environment(\.staticRender) var isStatic
    var theme: Theme
    var showDone = true

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 14) {
            if showDone {
                HStack {
                    Text("Setup").font(.system(size: 17, weight: .bold, design: design))
                    Spacer()
                    Button("Done") { store.showSetup = false }
                        .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
                }
            }

            section("PROGRAM") {
                HStack(spacing: 4) {
                    ForEach(Preset.allCases, id: \.self) { p in
                        Button { store.preset = p } label: {
                            Text(p.rawValue).font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(store.preset == p ? theme.accent : .clear))
                                .foregroundStyle(store.preset == p ? theme.onAccent : theme.text)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 10).fill(theme.card))
            }

            section(store.preset == .hard75 ? "HABITS · OFFICIAL RULES" : "HABITS") {
                if store.preset == .hard75 {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.hardHabits) { h in
                            HStack {
                                Image(systemName: h.symbol).frame(width: 18).foregroundStyle(theme.muted)
                                Text(h.title)
                                Spacer()
                                Text(h.kind == .counter ? "\(fmt(h.goal)) \(h.unit)" : h.kind.rawValue).foregroundStyle(theme.muted)
                            }
                            .font(.system(size: 12))
                        }
                        Label("Switch to Custom to edit habits", systemImage: "lock.fill").font(.system(size: 10)).foregroundStyle(theme.muted)
                    }
                } else {
                    VStack(spacing: 6) {
                        ForEach($store.customHabits) { $h in habitEditor($h) }
                        addButton("Add habit") { store.addHabit() }
                    }
                }
            }

            section("REMINDERS") {
                VStack(spacing: 6) {
                    ForEach($store.reminders) { $r in
                        HStack(spacing: 8) {
                            Button { r.isOn.toggle() } label: {
                                Image(systemName: r.isOn ? "bell.fill" : "bell.slash").frame(width: 18)
                                    .foregroundStyle(r.isOn ? theme.accent : theme.muted)
                            }.buttonStyle(.plain)
                            timeField($r.time)
                            field($r.label, "Label")
                            remove { store.removeReminder(r.id) }
                        }
                        .font(.system(size: 12))
                    }
                    addButton("Add reminder") { store.addReminder() }
                }
            }

            section("CHALLENGE") {
                HStack {
                    Text("Start").foregroundStyle(theme.muted)
                    dateField($store.startDate)
                    Spacer()
                    Text("Finish").foregroundStyle(theme.muted)
                    Text(store.endDate.dayMonth).fontWeight(.semibold)
                }
                .font(.system(size: 12))
            }

            Label("Everything stays on this Mac. No account, no cloud.", systemImage: "lock.shield")
                .font(.system(size: 10)).foregroundStyle(theme.muted)
        }
        .foregroundStyle(theme.text)
        .padding(16)

        if isStatic { content } else { ScrollView { content }.frame(maxHeight: 560) }
    }

    private var design: Font.Design { theme.serif ? .serif : .default }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 9, weight: .bold)).tracking(1.5).foregroundStyle(theme.muted)
            c()
        }
    }

    private func habitEditor(_ h: Binding<Habit>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: h.wrappedValue.symbol).frame(width: 18).foregroundStyle(theme.accent)
                field(h.title, "Habit name")
                Button {   // cycle kind: checkbox -> counter -> photo
                    let all = HabitKind.allCases
                    let k = all[(all.firstIndex(of: h.wrappedValue.kind)! + 1) % all.count]
                    h.wrappedValue.kind = k
                    h.wrappedValue.symbol = k.symbol
                    if k == .counter && h.wrappedValue.goal <= 1 { h.wrappedValue.goal = 10; h.wrappedValue.unit = "reps" }
                } label: {
                    HStack(spacing: 2) { Text(h.wrappedValue.kind.rawValue); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)) }
                        .font(.system(size: 11)).foregroundStyle(theme.muted)
                }
                .buttonStyle(.plain)
                remove { store.removeHabit(h.wrappedValue.id) }
            }
            if h.wrappedValue.kind == .counter {
                HStack(spacing: 6) {
                    Text("Goal").foregroundStyle(theme.muted)
                    numberField(h.goal)
                    Text("Step").foregroundStyle(theme.muted)
                    numberField(h.step)
                    field(h.unit, "unit (L, km, min)")
                }
                .font(.system(size: 11))
                .padding(.leading, 26)
            }
        }
        .font(.system(size: 12))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.card))
    }

    @ViewBuilder private func field(_ t: Binding<String>, _ placeholder: String) -> some View {
        if isStatic {
            Text(t.wrappedValue.isEmpty ? placeholder : t.wrappedValue).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            TextField(placeholder, text: t).textFieldStyle(.plain)
        }
    }

    @ViewBuilder private func numberField(_ v: Binding<Double>) -> some View {
        if isStatic {
            Text(fmt(v.wrappedValue)).frame(width: 44, alignment: .leading)
        } else {
            TextField("", value: v, format: .number).textFieldStyle(.plain).frame(width: 44)
        }
    }

    @ViewBuilder private func timeField(_ d: Binding<Date>) -> some View {
        if isStatic {
            Text(d.wrappedValue.hm).monospacedDigit().frame(width: 52, alignment: .leading)
        } else {
            DatePicker("", selection: d, displayedComponents: .hourAndMinute)
                .labelsHidden().datePickerStyle(.field).environment(\.locale, Locale(identifier: "en_GB")).frame(width: 60)
        }
    }

    @ViewBuilder private func dateField(_ d: Binding<Date>) -> some View {
        if isStatic {
            Text(d.wrappedValue.dayMonth).fontWeight(.semibold)
        } else {
            DatePicker("", selection: d, displayedComponents: .date)
                .labelsHidden().datePickerStyle(.field).environment(\.locale, Locale(identifier: "en_GB")).frame(width: 100)
        }
    }

    private func remove(_ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: "minus.circle.fill").foregroundStyle(rgb(0xFF453A)) }.buttonStyle(.plain)
    }

    private func addButton(_ title: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Label(title, systemImage: "plus.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }
}
