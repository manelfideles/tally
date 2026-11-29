// PROTOTYPE — renders each variant (with a fake menu bar above it) to PNG for quick review.
import SwiftUI
import AppKit

@MainActor
enum Snapshot {
    static func run(to dir: String) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for v in Store.variants {
            let store = Store(variant: v)
            let view = Mock().environmentObject(store)
            let r = ImageRenderer(content: view)
            r.scale = 2
            guard let cg = r.cgImage,
                  let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
            let path = "\(dir)/variant-\(v).png"
            try? png.write(to: URL(fileURLWithPath: path))
            print("wrote \(path)")
        }
    }
}

/// A fake menu bar strip with the variant's label, and the popover hanging below it.
private struct Mock: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 14) {
                Spacer()
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                MenuBarLabel()
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.25)))
                Text("Sun 29 Nov 9:41")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Color(red: 0.16, green: 0.2, blue: 0.3))

            CurrentVariant()
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.black.opacity(0.12)))
                .compositingGroup()
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                .padding(.trailing, 90)
                .padding(.bottom, 30)
        }
        .frame(width: 520)
        .background(LinearGradient(colors: [Color(red: 0.36, green: 0.45, blue: 0.62), Color(red: 0.62, green: 0.52, blue: 0.62)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}
