import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        Store.live.startReminders()
    }

    func applicationWillTerminate(_ notification: Notification) {
        Store.live.save()
    }
}

struct TallyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store.live

    var body: some Scene {
        MenuBarExtra {
            RootView().environmentObject(store)
        } label: {
            MenuBarLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Menu bar: tally glyph, today's done/total, streak.
struct MenuBarLabel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack {
            Image(nsImage: TallyGlyph.image)
            Text("\(store.doneCount(store.today))/\(store.habits.count)  \(Image(systemName: "flame.fill"))\(store.streak)")
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        TrackerView()
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { step(-1); return .handled }
            .onKeyPress(.rightArrow) { step(1); return .handled }
            .onKeyPress(.escape) {
                guard store.viewedPhoto != nil else { return .ignored }
                store.closePhoto()
                return .handled
            }
            .onAppear { store.closePhoto(); store.select(store.today) }   // the popover always opens on today
    }

    /// ←/→ move between photos while one is open, else between days.
    private func step(_ delta: Int) {
        if store.viewedPhoto != nil { store.stepPhoto(delta) } else { store.select(store.selectedDay + delta) }
    }
}

func argValue(_ flag: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
    return a[i + 1]
}
