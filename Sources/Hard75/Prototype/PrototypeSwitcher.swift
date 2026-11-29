// PROTOTYPE — design switcher. Compiled only in DEBUG builds. Delete with the variants.
import SwiftUI

struct PrototypeSwitcher: View {
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 10) {
            arrow("chevron.left") { store.cycle(-1) }
            Text("\(store.variant) — \(Store.names[store.variant] ?? "")")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .frame(minWidth: 150)
            arrow("chevron.right") { store.cycle(1) }
            Divider().frame(height: 14)
            Button("🎉") { store.celebrate() }.buttonStyle(.plain).help("Preview the day-complete celebration")
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Color.yellow))
        .shadow(radius: 3, y: 1)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.85))
        .overlay(alignment: .trailing) {
            Text("←/→").font(.system(size: 9, design: .monospaced)).foregroundStyle(.white.opacity(0.5)).padding(.trailing, 8)
        }
    }

    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 18, height: 18)
        }
        .buttonStyle(.plain)
    }
}
