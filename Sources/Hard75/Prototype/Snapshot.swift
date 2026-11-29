// PROTOTYPE — renders each variant to PNG for quick review:
//   variant-X.png        light + dark side by side, under a fake menu bar
//   variant-X-extra.png  celebration frame + setup panel (+ Journey tab for E)
import SwiftUI
import AppKit

@MainActor
enum Snapshot {
    static func run(to dir: String) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for v in Store.variants {
            let s = Store(variant: v)
            write(HStack(alignment: .top, spacing: 0) {
                Mock(scheme: .light) { CurrentVariant() }
                Mock(scheme: .dark) { CurrentVariant() }
            }.environmentObject(s), "\(dir)/variant-\(v).png")

            let done = Store(variant: v)
            for i in done.hardHabits.indices { done.hardHabits[i].progress = done.hardHabits[i].goal }
            done.capturePhoto(done.hardHabits.last!.id)
            done.celebrateAt = nil   // the frozen frame below replaces the live overlay
            let setup = Store(variant: v); setup.preset = .custom; setup.showSetup = true

            write(HStack(alignment: .top, spacing: 0) {
                Mock(scheme: .dark) { Celebrating() }.environmentObject(done)
                if v == "E" {
                    Mock(scheme: .light) { VariantE(tab: 1) }.environmentObject(s)
                    Mock(scheme: .dark) { VariantE(tab: 2) }.environmentObject(setup)
                } else {
                    Mock(scheme: .light) { CurrentVariant() }.environmentObject(setup)
                }
            }, "\(dir)/variant-\(v)-extra.png")
        }
    }

    private static func write<V: View>(_ view: V, _ path: String) {
        let r = ImageRenderer(content: view.environment(\.staticRender, true))
        r.scale = 2
        guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}

/// The variant, frozen mid-confetti (the live app animates it).
private struct Celebrating: View {
    @EnvironmentObject var store: Store
    var body: some View {
        CurrentVariant()
            .overlay { Celebration(start: .now, frozenAt: 0.55, theme: Theme(bg: .black, card: rgb(0x1C1C1E), text: .white, muted: rgb(0x8E8E93), accent: .green, onAccent: .black)) }
    }
}

/// A fake menu bar strip with the variant's label, and the popover hanging below it.
private struct Mock<Content: View>: View {
    @EnvironmentObject var store: Store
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
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.black.opacity(0.15)))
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
