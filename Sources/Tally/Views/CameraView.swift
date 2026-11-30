import SwiftUI
import AppKit
import AVFoundation

/// In-popover camera overlay: a scrim plus a centred card, like `ConfirmCard`.
struct CameraView: View {
    @EnvironmentObject var store: Store
    @Environment(\.staticRender) var isStatic
    @StateObject private var camera = CameraController()
    let habitID: UUID
    var theme: Theme
    /// Snapshots and layout tests only: shows the countdown in static mode.
    var staticCountdown: Int? = nil

    /// The countdown shown now: the live one, or the fixed one in static mode.
    private var countdown: Int? { isStatic ? staticCountdown : camera.countdown }

    private var title: String {
        store.habits(on: store.selectedDay).first { $0.id == habitID }?.title ?? "Progress photo"
    }

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.35)).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(theme.f(16, .bold))
                previewArea
                    .overlay { countdownDigit }   // outside the mirrored preview, so the digit reads correctly
                    .frame(width: 304, height: 228)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
                timerRow
                HStack(spacing: 8) {
                    button("Cancel", filled: false) { camera.stop(); store.cancelCamera() }
                        .keyboardShortcut(.cancelAction)
                    buttons
                }
                .padding(.top, 2)
            }
            .foregroundStyle(theme.text)
            .onAppear { if !isStatic { camera.start() } }
            .onDisappear { camera.stop() }
            .padding(18)
            .frame(width: 340)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.bg).shadow(color: .black.opacity(0.3), radius: 16, y: 6))
        }
    }

    @ViewBuilder private var buttons: some View {
        if isStatic {
            if countdown == nil { button("Take", filled: true) {} } else { button("Cancel timer", filled: true) {} }
        } else {
            switch camera.phase {
            case .live:
                if countdown == nil {
                    button("Take", filled: true) { camera.take(after: store.cameraTimer.seconds) }
                } else {
                    button("Cancel timer", filled: true) { camera.cancelCountdown() }
                }
            case .captured:
                button("Retake", filled: false) { camera.retake() }
                button("Use photo", filled: true) {
                    if let img = camera.captured { camera.stop(); store.useCameraPhoto(img) }
                }
            case .denied:
                button("Open Settings", filled: true) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") { NSWorkspace.shared.open(url) }
                }
            default: EmptyView()
            }
        }
    }

    /// The 4:3 area. Same size in every phase, so the card never jumps.
    @ViewBuilder private var previewArea: some View {
        if isStatic {
            placeholder
        } else {
            switch camera.phase {
            case .requesting: ZStack { Rectangle().fill(theme.card); ProgressView().controlSize(.small) }
            case .live:
                CameraPreview(session: camera.previewSession).scaleEffect(x: -1, y: 1)   // mirrored like Photo Booth
            case .captured:
                if let img = camera.captured {
                    Image(nsImage: img).resizable().scaledToFill().frame(width: 304, height: 228).clipped()   // already mirrored
                } else { placeholder }
            case .unbundled:
                message("Camera needs the installed app. Run `make install`, then open ~/Applications/Tally.app. You can still upload a photo.")
            case .denied: message("Camera access is off for Tally.")
            case .noDevice: message("No camera found.")
            case .failed: message("The camera could not start.")
            }
        }
    }

    /// Whether a timer choice makes sense in the current phase. The row still takes its space when hidden, so the card never jumps.
    private var showsTimer: Bool {
        if isStatic { return true }
        switch camera.phase {
        case .requesting, .live, .captured: return true
        case .unbundled, .denied, .noDevice, .failed: return false
        }
    }

    /// Four shape-drawn chips (a native Picker does not render in `ImageRenderer`). Fixed height in every phase.
    private var timerRow: some View {
        let locked = countdown != nil
        return HStack(spacing: 6) {
            Image(systemName: "timer").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.muted)
                .frame(width: 20).accessibilityHidden(true)
            ForEach(CameraTimer.allCases, id: \.self) { choice in
                let selected = store.cameraTimer == choice
                Button { store.cameraTimer = choice } label: {
                    Text(choice.label).font(theme.f(12, .semibold))
                        .foregroundStyle(selected ? theme.onAccent : theme.text)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).fill(selected ? theme.accent : theme.card))
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .opacity(locked && !selected ? 0.5 : 1)
                .accessibilityLabel("Timer \(choice == .off ? "off" : "\(choice.seconds) seconds")")
                .accessibilityValue(selected ? "selected" : "not selected")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .frame(height: 26)
        .opacity(showsTimer ? 1 : 0)
        .allowsHitTesting(showsTimer)
        .accessibilityHidden(!showsTimer)
    }

    @ViewBuilder private var countdownDigit: some View {
        if let n = countdown {
            Text("\(n)")
                .font(.system(size: 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 8)
                .accessibilityLabel("Photo in \(n) seconds")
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

/// Hosts an `AVCaptureVideoPreviewLayer`. Created and configured on main only.
private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession?

    func makeNSView(context: Context) -> PreviewNSView {
        let v = PreviewNSView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateNSView(_ v: PreviewNSView, context: Context) {}

    final class PreviewNSView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()
        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(previewLayer)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() {
            super.layout()
            previewLayer.frame = bounds
        }
    }
}
