import SwiftUI
import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
        if ReminderAlerts.isBundled { UNUserNotificationCenter.current().delegate = self }
        Store.live.startReminders()
    }
    /// Show alerts as a banner even while Tally is the active app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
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
            .onKeyPress(.leftArrow) { store.select(store.selectedDay - 1); return .handled }
            .onKeyPress(.rightArrow) { store.select(store.selectedDay + 1); return .handled }
            .onAppear { store.select(store.today) }   // the popover always opens on today
    }
}

func argValue(_ flag: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
    return a[i + 1]
}
