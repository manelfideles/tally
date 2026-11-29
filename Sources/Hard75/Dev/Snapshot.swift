// DEV TOOL — `make snapshots` renders the popover to PNG for design review.
//   tracker.png        today, light + dark
//   tracker-extra.png  celebration (dark) · editing a past day (light) · setup in Custom (dark)
import SwiftUI
import AppKit

@MainActor
enum Snapshot {
    static func run(to dir: String) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        let s = Store()
        write(HStack(alignment: .top, spacing: 0) {
            Mock(scheme: .light) { TrackerView() }
            Mock(scheme: .dark) { TrackerView() }
        }.environmentObject(s), "\(dir)/tracker.png")

        let done = Store()
        for h in done.hardHabits {   // adjust() clamps to the goal, so +100 steps = done
            if h.kind == .photo { done.capturePhoto(h.id) } else { done.adjust(h.id, 100) }
        }
        done.celebration = (done.today, .now)
        done.frozenCelebration = 0.55

        let past = Store(); past.select(9)
        let setup = Store(); setup.preset = .custom; setup.showSetup = true

        write(HStack(alignment: .top, spacing: 0) {
            Mock(scheme: .dark) { TrackerView() }.environmentObject(done)
            Mock(scheme: .light) { TrackerView() }.environmentObject(past)
            Mock(scheme: .dark) { TrackerView() }.environmentObject(setup)
        }, "\(dir)/tracker-extra.png")
    }

    private static func write<V: View>(_ view: V, _ path: String) {
        let r = ImageRenderer(content: view.environment(\.staticRender, true))
        r.scale = 2
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}

/// A fake menu bar strip with the label, and the popover hanging below it.
private struct Mock<Content: View>: View {
    var scheme: ColorScheme
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 14) {
                Spacer()
                Image(systemName: "wifi")
                MenuBarLabel()
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.25)))
                Text("Sun 29 Nov 09:41")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(scheme == .dark ? rgb(0x1A1A1E) : rgb(0x2A3550))

            content
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.black.opacity(0.15)))
                .compositingGroup()
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                .padding(.horizontal, 24)
                .padding(.bottom, 30)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, scheme)
        .background(scheme == .dark
            ? LinearGradient(colors: [rgb(0x23263A), rgb(0x3B2A3A)], startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(colors: [rgb(0x7FA0D0), rgb(0xD8B4C8)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}
