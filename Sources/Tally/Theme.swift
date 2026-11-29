import SwiftUI

enum FieldStyle { case filled, underline, outline }

struct Theme {
    var bg: Color
    var pane: Color
    var card: Color
    var text: Color
    var muted: Color
    var accent: Color
    var onAccent: Color
    var flame: Color
    var danger: Color = rgb(0xE5484D)
    var moods: [Color]           // 1 (awful) ... 5 (great)
    var font: Font.Design = .default
    var radius: CGFloat = 10
    var field: FieldStyle = .filled

    func mood(_ level: Int) -> Color { moods[max(1, min(5, level)) - 1] }
    func f(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: font) }

    /// "Graphite": neutral stone/graphite surfaces; vivid green accent and mood colours used sparingly.
    static func graphite(_ scheme: ColorScheme) -> Theme {
        let moods = [rgb(0xEF4D43), rgb(0xF7922F), rgb(0xF2C230), rgb(0x7DCB4B), rgb(0x22B865)]
        return scheme == .dark
            ? Theme(bg: rgb(0x18181A), pane: rgb(0x111113), card: rgb(0x262629), text: rgb(0xECECEC), muted: rgb(0x8B8B91),
                    accent: rgb(0x3DD27A), onAccent: rgb(0x0E0E0E), flame: rgb(0xFF8A2A), moods: moods)
            : Theme(bg: rgb(0xFBFBF9), pane: rgb(0xF0EFEB), card: rgb(0xE8E7E2), text: rgb(0x1E1E20), muted: rgb(0x85858A),
                    accent: rgb(0x1DA652), onAccent: .white, flame: rgb(0xF57C1F), moods: moods)
    }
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
