import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    }
}

struct Hard75App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store(variant: argValue("--variant") ?? "G")

    var body: some Scene {
        MenuBarExtra {
            RootView().environmentObject(store)
        } label: {
            MenuBarLabel().environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The text in the macOS menu bar. Each variant proposes its own label.
struct MenuBarLabel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        switch store.variant {
        case "H": HStack { Image(systemName: "flame"); Text("\(store.completedDays)/75 · \(store.doneCount)/\(store.habits.count)") }
        case "I": HStack { Image(systemName: "checkmark.circle"); Text("\(store.doneCount)/\(store.habits.count)") }
        default: HStack { Image(systemName: "flame.fill"); Text("\(store.streak) · \(store.doneCount)/\(store.habits.count)") }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            CurrentVariant()
            #if DEBUG
            PrototypeSwitcher()
            #endif
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { store.cycle(-1); return .handled }
        .onKeyPress(.rightArrow) { store.cycle(1); return .handled }
    }
}

struct CurrentVariant: View {
    @EnvironmentObject var store: Store
    var body: some View {
        switch store.variant {
        case "H": VariantH()
        case "I": VariantI()
        default: VariantG()
        }
    }
}

func argValue(_ flag: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
    return a[i + 1]
}
