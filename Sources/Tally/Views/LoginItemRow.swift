import SwiftUI

/// "Open at login" row for Setup. The switch is drawn with shapes so ImageRenderer can render it.
struct LoginItemRow: View {
    var theme: Theme
    @ObservedObject private var login = LoginItem.shared
    @Environment(\.staticRender) private var isStatic
    @Environment(\.loginUIOverride) private var override

    var body: some View {
        let ui = override ?? LoginUI.make(status: login.status, error: login.error)
        VStack(spacing: 6) {
            Button { login.setEnabled(!ui.isOn) } label: {
                HStack {
                    Text("Open at login")
                    Spacer()
                    ThemedSwitch(theme: theme, isOn: ui.isOn)
                }
                .frame(maxWidth: .infinity, minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!ui.isEnabled)
            .opacity(ui.isEnabled ? 1 : 0.45)
            .accessibilityLabel("Open at login")
            .accessibilityValue(ui.isOn ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)

            if let m = ui.message {
                Text(m).font(theme.f(11))
                    .foregroundStyle(ui.messageIsError ? theme.danger : theme.muted)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if ui.showsButton {
                Button { login.openLoginItems() } label: {
                    Text("Open Login Items").font(theme.f(13, .semibold)).foregroundStyle(theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.accent.opacity(0.5)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { if !isStatic { login.refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !isStatic { login.refresh() }
        }
    }
}

private struct ThemedSwitch: View {
    var theme: Theme
    var isOn: Bool

    var body: some View {
        Capsule().fill(isOn ? theme.accent : theme.muted.opacity(0.35))
            .frame(width: 40, height: 24)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? theme.onAccent : theme.text).frame(width: 18, height: 18).padding(3)
            }
            .animation(.easeInOut(duration: 0.15), value: isOn)
    }
}
