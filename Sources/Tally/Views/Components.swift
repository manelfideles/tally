import SwiftUI

// MARK: - Smiley faces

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

/// Five faces for the selected day; the chosen one takes its mood colour (the same colour its square gets).
struct MoodPicker: View {
    @EnvironmentObject var store: Store
    var theme: Theme
    var size: CGFloat = 22

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { lvl in
                let on = store.mood(store.selectedDay) == lvl
                Button { store.setMood(lvl) } label: {
                    Smiley(level: lvl, size: size, fill: on ? theme.mood(lvl) : nil,
                           stroke: on ? theme.mood(lvl) : theme.muted.opacity(0.35), features: on ? .white : theme.muted)
                        .padding(2)
                        // An unselected face has no fill, and a plain button only hears clicks on drawn pixels.
                        // Without this, a click inside the outline falls through. The whole cell is the target.
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 75-day grid (squircles, tinted by mood, tap a past day to edit it)

struct DayGrid: View {
    @EnvironmentObject var store: Store
    var theme: Theme
    var columns = 10
    var cell: CGFloat = 11
    var spacing: CGFloat = 4.8

    var body: some View {
        let rows = Int((Double(store.totalDays) / Double(columns)).rounded(.up))
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: spacing) {
                    ForEach(0..<columns, id: \.self) { c in
                        let n = r * columns + c + 1
                        if n <= store.totalDays { square(n) }
                    }
                }
            }
        }
    }

    private func shape() -> RoundedRectangle { RoundedRectangle(cornerRadius: cell * 0.32, style: .continuous) }

    @ViewBuilder private func square(_ n: Int) -> some View {
        let future = n > store.today
        let complete = !future && store.isComplete(n)
        let selected = n == store.selectedDay
        ZStack {
            if complete {
                shape().fill(store.mood(n).map(theme.mood) ?? theme.text)
            } else if future {
                shape().fill(theme.muted.opacity(0.18))
            } else if n < store.today {
                // past day with something not logged: faint mood tint + dashed orange edge = "finish me"
                shape().fill((store.mood(n).map(theme.mood) ?? theme.muted).opacity(0.3))
                shape().stroke(theme.flame, style: StrokeStyle(lineWidth: 1.3, dash: [2.2, 1.6]))
            } else {
                // today in progress: outline + inner square that grows with the day's progress
                shape().stroke(theme.muted.opacity(0.6), lineWidth: 1.2)
                let s = cell * store.fraction(n)
                RoundedRectangle(cornerRadius: s * 0.3, style: .continuous).fill(theme.text.opacity(0.8)).frame(width: s, height: s)
            }
        }
        .frame(width: cell, height: cell)
        .overlay {
            if selected { RoundedRectangle(cornerRadius: cell * 0.45, style: .continuous).stroke(theme.accent, lineWidth: 1.6).padding(-2.6) }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !future { store.select(n) } }
        .help(future ? "" : "Day \(n) · \(store.date(of: n).dayMonth)")
    }
}

// MARK: - Photo controls (webcam or upload)

struct PhotoButtons: View {
    @EnvironmentObject var store: Store
    let entry: HabitEntry
    var theme: Theme
    var size: CGFloat = 26

    var body: some View {
        if let img = entry.photo {
            HStack(spacing: 6) {
                Button { store.viewPhoto(entry.id) } label: {
                    Image(nsImage: img).resizable().scaledToFill()
                        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("View photo")
                Button { store.clearPhoto(entry.id) } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: size * 0.4, weight: .bold))
                }
                .buttonStyle(.plain).foregroundStyle(theme.muted)
            }
        } else {
            HStack(spacing: 4) {
                circle("camera") { store.openCamera(entry.id) }
                circle("square.and.arrow.up") { store.uploadPhoto(entry.id) }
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

// MARK: - Photo viewer

/// A saved photo, large. It fills the right pane and leaves the day grid visible.
/// Under the photo: a strip of its neighbours and "N of M photos". ‹ › move between photos; ✕ closes.
struct PhotoViewer: View {
    @EnvironmentObject var store: Store
    let ref: PhotoRef
    var theme: Theme
    private let reach = 3   // neighbours shown on each side. No ScrollView: it does not draw in ImageRenderer stills.

    var body: some View {
        let line = store.photoTimeline
        let index = line.firstIndex(of: ref)
        let title = store.entries(ref.day).first { $0.id == ref.habit }?.habit.title ?? "Photo"
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                    Text("Day \(ref.day) · \(store.date(of: ref.day).dayMonth)")
                        .font(.system(size: 11)).foregroundStyle(theme.muted)
                }
                Spacer()
                round("chevron.left", enabled: (index ?? 0) > 0, help: "Previous photo") { store.stepPhoto(-1) }
                round("chevron.right", enabled: (index ?? line.count - 1) < line.count - 1, help: "Next photo") { store.stepPhoto(1) }
                round("xmark", enabled: true, help: "Close") { store.closePhoto() }
            }
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.card.opacity(0.6))
                if let img = store.photo(ref) {
                    Image(nsImage: img).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)).padding(6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let index {
                strip(line, index)
                Text("\(index + 1) of \(line.count) photo\(line.count == 1 ? "" : "s")")
                    .font(.system(size: 11)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .background(theme.bg)
        .contentShape(Rectangle())
        .onTapGesture {}   // taps stop here: nothing under the viewer reacts
    }

    /// Up to 7 thumbnails around the current photo. The window slides at either end, so it stays full when it can.
    private func strip(_ line: [PhotoRef], _ index: Int) -> some View {
        let size = min(line.count, 2 * reach + 1)
        let start = max(0, min(line.count - size, index - reach))
        return HStack(spacing: 6) {
            ForEach(Array(line[start..<start + size].enumerated()), id: \.offset) { _, r in
                let now = r == ref
                Group {
                    if let img = store.photo(r) { Image(nsImage: img).resizable().scaledToFill() } else { theme.card }
                }
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(theme.accent, lineWidth: now ? 2 : 0))
                .opacity(now ? 1 : 0.5)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func round(_ symbol: String, enabled: Bool, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 24, height: 24)
                .background(Circle().fill(theme.card.opacity(enabled ? 1 : 0.4)))
                .foregroundStyle(enabled ? theme.text : theme.muted.opacity(0.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }
}

// MARK: - Celebration (confetti + badge)

struct Celebration: View {
    let day: Int
    let streak: Int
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
                    c.fill(rand(i, 5) > 0.7 ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: 1.5), with: .color(colors[i % colors.count]))
                }
            }
            VStack(spacing: 4) {
                Image(systemName: "flame.fill").font(.system(size: 30)).foregroundStyle(theme.flame)
                Text("Day \(day) complete").font(theme.f(17, .bold))
                Text("\(streak)-day streak").font(theme.f(12, .medium)).foregroundStyle(theme.muted)
            }
            .foregroundStyle(theme.text)
            .padding(.horizontal, 22).padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.bg).shadow(color: .black.opacity(0.25), radius: 12, y: 4))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.muted.opacity(0.25)))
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
            if let c = store.celebration {
                Celebration(day: c.day, streak: store.streak, start: c.at, frozenAt: store.frozenCelebration, theme: theme)
            }
        }
    }
}

// MARK: - Confirmation (in the popover, so it never loses focus)

struct ConfirmCard: View {
    @EnvironmentObject var store: Store
    let pending: PendingConfirm
    var theme: Theme

    private var title: String {
        switch pending {
        case .switchProgram(let p): "Switch to \(p.rawValue)?"
        case .startOver: "Start over?"
        }
    }
    private var action: String {
        switch pending {
        case .switchProgram: "Switch program"
        case .startOver: "Start over"
        }
    }

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.35))
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 22)).foregroundStyle(theme.danger)
                Text(title).font(theme.f(16, .bold))
                Text("Tally runs one challenge at a time. This ends your current challenge (day \(store.today), \(store.completedDays) days done) and deletes its logs and photos. Day 1 starts today.")
                    .font(theme.f(12)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button { store.cancelConfirm() } label: {
                        Text("Cancel").font(theme.f(13, .semibold)).frame(maxWidth: .infinity, minHeight: 32)
                            .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.card))
                    }
                    .buttonStyle(.plain)
                    Button { store.confirm() } label: {
                        Text(action).font(theme.f(13, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 32)
                            .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(theme.danger))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .foregroundStyle(theme.text)
            .padding(18)
            .frame(width: 320)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.bg).shadow(color: .black.opacity(0.3), radius: 16, y: 6))
        }
    }
}

// MARK: - Menu bar glyph (the app icon's tally marks + check, as a template image)

enum TallyGlyph {
    static let image: NSImage = {
        let size: CGFloat = 16
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            // icon.svg content box ≈ x 120…400, y 130…380 → fit into 16 pt
            let k = size / 280
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 120) * k, y: (y - 128) * k + 0.5) }
            ctx.setLineCap(.round); ctx.setLineJoin(.round)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(34 * k)
            for x in [172.0, 228, 284, 340] { ctx.move(to: p(x, 148)); ctx.addLine(to: p(x, 364)) }
            ctx.strokePath()
            func check() { ctx.move(to: p(134, 278)); ctx.addLine(to: p(204, 340)); ctx.addLine(to: p(384, 178)) }
            ctx.setBlendMode(.clear); ctx.setLineWidth(74 * k); check(); ctx.strokePath()
            ctx.setBlendMode(.normal); ctx.setLineWidth(38 * k); check(); ctx.strokePath()
            return true
        }
        img.isTemplate = true
        return img
    }()
}
