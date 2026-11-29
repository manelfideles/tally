import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    }
}

struct Hard75App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store()

    var body: some Scene {
        MenuBarExtra {
            RootView().environmentObject(store)
        } label: {
            MenuBarLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Menu bar text: streak · today's done/total.
struct MenuBarLabel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        HStack {
            Image(systemName: "flame.fill")
            Text("\(store.streak) · \(store.doneCount(store.today))/\(store.habits.count)")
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
