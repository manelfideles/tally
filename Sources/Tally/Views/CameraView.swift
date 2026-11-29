import SwiftUI
import AppKit

/// In-popover camera overlay: a scrim plus a centred card, like `ConfirmCard`.
struct CameraView: View {
    @EnvironmentObject var store: Store
    @Environment(\.staticRender) var isStatic
    let habitID: UUID
    var theme: Theme

    private var title: String {
        store.habits(on: store.selectedDay).first { $0.id == habitID }?.title ?? "Progress photo"
    }

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.35)).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(theme.f(16, .bold))
                previewArea
                    .frame(width: 304, height: 228)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
                HStack(spacing: 8) {
                    button("Cancel", filled: false) { store.cancelCamera() }
                        .keyboardShortcut(.cancelAction)
                    if isStatic { button("Take", filled: true) {} }
                }
                .padding(.top, 2)
            }
            .foregroundStyle(theme.text)
            .padding(18)
            .frame(width: 340)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.bg).shadow(color: .black.opacity(0.3), radius: 16, y: 6))
        }
    }

    /// The 4:3 area. Slice S3 swaps its content for the live preview and the other phases.
    @ViewBuilder private var previewArea: some View {
        if isStatic || Bundle.main.bundleIdentifier != nil {
            placeholder
        } else {
            message("Camera needs the installed app. Run `make install`, then open ~/Applications/Tally.app. You can still upload a photo.")
        }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(theme.card)
            VStack(spacing: 8) {
                Image(systemName: "person.crop.square.fill").font(.system(size: 64)).foregroundStyle(theme.muted)
                Text("Camera preview").font(theme.f(11)).foregroundStyle(theme.muted)
            }
        }
    }

    private func message(_ text: String) -> some View {
        ZStack {
            Rectangle().fill(theme.card)
            Text(text).font(theme.f(12)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                .padding(20).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func button(_ label: String, filled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(theme.f(13, .semibold)).foregroundStyle(filled ? theme.onAccent : theme.text)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(filled ? theme.accent : theme.card))
        }
        .buttonStyle(.plain)
    }
}
