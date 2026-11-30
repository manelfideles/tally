import SwiftUI

// `swift run Tally --screenshots docs/screenshots` renders the README screenshots and exits.
if CommandLine.arguments.contains("--screenshots") {
    MainActor.assumeIsolated {
        Screenshots.run(to: argValue("--screenshots") ?? "docs/screenshots")
    }
    exit(0)
}

if CommandLine.arguments.contains("--selftest") {
    let area = argValue("--selftest").flatMap { $0.hasPrefix("--") ? nil : $0 }
    let code: Int32 = MainActor.assumeIsolated {
        if let area, !SelfTest.areas.contains(area) {
            fputs("unknown selftest area '\(area)'. Known areas: \(SelfTest.areas.joined(separator: ", "))\n", stderr)
            return 2
        }
        return SelfTest.run(area: area) ? 0 : 1
    }
    exit(code)
}

TallyApp.main()
