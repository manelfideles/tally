import SwiftUI
import ServiceManagement

/// Open-at-login state. The system is the only source of truth: nothing is saved in data.json.
enum LoginStatus: Equatable { case enabled, disabled, requiresApproval, notFound, unbundled }

/// The seam between the model and the system. Selftest uses a fake.
protocol LoginService {
    var status: LoginStatus { get }
    func register() throws
    func unregister() throws
}

/// Used when the binary has no bundle (`make run`). It never touches the system.
struct UnbundledLoginService: LoginService {
    var status: LoginStatus { .unbundled }
    func register() throws {}
    func unregister() throws {}
}

/// The only code that names SMAppService.mainApp. Never created in an unbundled binary.
struct SystemLoginService: LoginService {
    var status: LoginStatus { LoginItem.login(from: SMAppService.mainApp.status) }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

/// What the row shows for one state. Pure, so selftest can check every row.
struct LoginUI: Equatable {
    var isOn: Bool
    var isEnabled: Bool
    var message: String?
    var messageIsError: Bool
    var showsButton: Bool

    static func make(status: LoginStatus, error: String?) -> LoginUI {
        var ui: LoginUI
        switch status {
        case .enabled:
            ui = LoginUI(isOn: true, isEnabled: true, message: nil, messageIsError: false, showsButton: false)
        case .disabled:
            ui = LoginUI(isOn: false, isEnabled: true, message: nil, messageIsError: false, showsButton: false)
        case .requiresApproval:
            ui = LoginUI(isOn: true, isEnabled: true, message: "Allow Tally in Login Items to finish.", messageIsError: false, showsButton: true)
        case .notFound:
            ui = LoginUI(isOn: false, isEnabled: true, message: "macOS can't find Tally. Open it from ~/Applications.", messageIsError: false, showsButton: false)
        case .unbundled:
            ui = LoginUI(isOn: false, isEnabled: false, message: "Install Tally.app (make install) to enable.", messageIsError: false, showsButton: false)
        }
        if let error {
            ui.message = error
            ui.messageIsError = true
        }
        return ui
    }
}

@MainActor
final class LoginItem: ObservableObject {
    /// No bundle id means a bare binary: use the safe service, so SMAppService.mainApp is never evaluated.
    static let shared = LoginItem(service: Bundle.main.bundleIdentifier == nil ? UnbundledLoginService() : SystemLoginService())

    private let service: LoginService
    @Published private(set) var status: LoginStatus
    @Published private(set) var error: String?

    init(service: LoginService) {
        self.service = service
        self.status = service.status
    }

    /// Read the system again. A stale error must not outlive the next look.
    func refresh() {
        status = service.status
        error = nil
    }

    func setEnabled(_ on: Bool) {
        error = nil
        do {
            if on, status == .disabled || status == .notFound {
                try service.register()
            } else if !on, status == .enabled || status == .requiresApproval {
                try service.unregister()
            }
        } catch {
            self.error = Self.errorText(error)
        }
        status = service.status
    }

    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    /// Pure mapping from the system enum.
    nonisolated static func login(from s: SMAppService.Status) -> LoginStatus {
        switch s {
        case .enabled: return .enabled
        case .notRegistered: return .disabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .notFound
        }
    }

    /// One short line. The whole string is at most 70 characters.
    static func errorText(_ e: Error) -> String {
        let prefix = "Couldn't change it: "
        var text = e.localizedDescription.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if text.hasSuffix(".") { text.removeLast() }
        let s = prefix + text
        guard s.count > 70 else { return s }
        return String(s.prefix(69)) + "…"
    }
}

/// Lets selftest draw each state without the live model or the system.
private struct LoginUIOverrideKey: EnvironmentKey { static let defaultValue: LoginUI? = nil }
extension EnvironmentValues {
    var loginUIOverride: LoginUI? {
        get { self[LoginUIOverrideKey.self] }
        set { self[LoginUIOverrideKey.self] = newValue }
    }
}
