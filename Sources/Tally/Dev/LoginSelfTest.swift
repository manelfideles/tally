// DEV TOOL — selftest checks for Open at login. Never touches SMAppService.
import SwiftUI

private final class FakeLoginService: LoginService {
    var status: LoginStatus
    var statusAfterRegister: LoginStatus?
    var registerError: Error?
    var registers = 0, unregisters = 0
    init(_ s: LoginStatus) { status = s }
    func register() throws {
        registers += 1
        if let registerError { throw registerError }
        status = statusAfterRegister ?? .enabled
    }
    func unregister() throws { unregisters += 1; status = .disabled }
}

@MainActor
enum LoginSelfTest {
    static func run(_ check: (Bool, String) -> Void) {
        // 1. State to UI mapping.
        func ui(_ s: LoginStatus) -> LoginUI { LoginUI.make(status: s, error: nil) }
        let rows: [(LoginStatus, Bool, Bool, String?, Bool)] = [
            (.enabled, true, true, nil, false),
            (.disabled, false, true, nil, false),
            (.requiresApproval, true, true, "Allow Tally in Login Items to finish.", true),
            (.notFound, false, true, "macOS can't find Tally. Open it from ~/Applications.", false),
            (.unbundled, false, false, "Install Tally.app (make install) to enable.", false),
        ]
        for (s, on, en, msg, btn) in rows {
            let u = ui(s)
            check(u.isOn == on && u.isEnabled == en && u.message == msg && u.showsButton == btn && !u.messageIsError, "login row \(s)")
        }
        let e = LoginUI.make(status: .requiresApproval, error: "x")
        check(e.message == "x" && e.messageIsError && e.showsButton, "login error replaces the hint, button stays")

        // 2. Model with a fake service.
        func model(_ s: LoginStatus) -> (LoginItem, FakeLoginService) { let f = FakeLoginService(s); return (LoginItem(service: f), f) }
        var (m, f) = model(.disabled)
        m.setEnabled(true)
        check(f.registers == 1 && m.status == .enabled, "login: disabled + on registers once")
        (m, f) = model(.enabled); m.setEnabled(true)
        check(f.registers == 0 && f.unregisters == 0, "login: enabled + on does nothing")
        (m, f) = model(.enabled); m.setEnabled(false)
        check(f.unregisters == 1 && m.status == .disabled, "login: enabled + off unregisters once")
        (m, f) = model(.disabled); m.setEnabled(false)
        check(f.registers == 0 && f.unregisters == 0, "login: disabled + off does nothing")
        (m, f) = model(.disabled)
        f.registerError = NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "Nope."])
        m.setEnabled(true)
        check(m.error?.hasPrefix("Couldn't change it") == true && m.status == f.status && m.status == .disabled, "login: failed register sets error, status re-read")
        m.refresh()
        check(m.error == nil, "login: refresh clears the error")
        (m, f) = model(.disabled); f.statusAfterRegister = .requiresApproval; m.setEnabled(true)
        check(m.status == .requiresApproval, "login: status follows the system after register")
        let u = LoginItem(service: UnbundledLoginService())
        u.setEnabled(true)
        check(UnbundledLoginService().status == .unbundled && u.status == .unbundled && u.error == nil, "login: unbundled stays off, no error")

        // 3. System status mapping (enum values only; SMAppService.mainApp is never read).
        check(LoginItem.login(from: .enabled) == .enabled, "login map: enabled")
        check(LoginItem.login(from: .notRegistered) == .disabled, "login map: notRegistered -> disabled")
        check(LoginItem.login(from: .requiresApproval) == .requiresApproval, "login map: requiresApproval")
        check(LoginItem.login(from: .notFound) == .notFound, "login map: notFound")

        // 4. Error text.
        let short = LoginItem.errorText(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad   thing.\n"]))
        check(short == "Couldn't change it: Bad thing", "login error text is collapsed and trimmed")
        let long = LoginItem.errorText(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: String(repeating: "word ", count: 40)]))
        check(long.count <= 70 && long.hasSuffix("…"), "login error text is cut to 70 characters (\(long.count))")

        // 6. Epic integration: the worst real combination in the installed app —
        //    reminder alerts denied (TALLY-2 hint) AND login approval needed with an error (TALLY-4).
        let worstLogin = LoginUI.make(status: .requiresApproval, error: LoginItem.errorText(
            NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: String(repeating: "word ", count: 40)])))
        for scheme in [ColorScheme.light, .dark] {
            let store = Store.sample()
            store.preset = .custom
            store.alertStatus = .denied
            let r = ImageRenderer(content: SetupView(theme: .graphite(scheme)).environmentObject(store)
                .environment(\.colorScheme, scheme).environment(\.loginUIOverride, worstLogin)
                .environment(\.staticRender, true))
            r.scale = 1
            let h = r.cgImage?.height ?? 0
            check(h > 300 && h <= 720, "Setup fits in \(h) pt with alerts denied + login approval error (\(scheme))")
        }

        // 5. Height guard: Setup never scrolls, so every state must fit in 720 pt.
        let longError = LoginItem.errorText(NSError(domain: "x", code: 1, userInfo: [NSLocalizedDescriptionKey: String(repeating: "word ", count: 40)]))
        let states: [(String, LoginUI)] = [
            ("enabled", ui(.enabled)), ("disabled", ui(.disabled)), ("requiresApproval", ui(.requiresApproval)),
            ("notFound", ui(.notFound)), ("unbundled", ui(.unbundled)),
            ("requiresApproval+error", LoginUI.make(status: .requiresApproval, error: longError)),
        ]
        for scheme in [ColorScheme.light, .dark] {
            for preset in [Preset.custom, .hard75] {
                for (name, state) in states {
                    let store = Store.sample()
                    store.preset = preset
                    let view = SetupView(theme: .graphite(scheme))
                        .environmentObject(store)
                        .environment(\.colorScheme, scheme)
                        .environment(\.loginUIOverride, state)
                    let r = ImageRenderer(content: view.environment(\.staticRender, true))
                    r.scale = 1
                    guard let cg = r.cgImage else { check(false, "render Setup \(name)"); continue }
                    check(cg.width == 600 && cg.height > 300 && cg.height <= 720,
                          "Setup fits in \(cg.height) pt (\(name), \(scheme), \(preset.rawValue))")
                }
            }
        }
    }
}
