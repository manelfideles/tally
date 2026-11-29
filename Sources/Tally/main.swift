import SwiftUI

// `swift run Tally --screenshots docs/screenshots` renders the README screenshots and exits.
if CommandLine.arguments.contains("--screenshots") {
    MainActor.assumeIsolated {
        Screenshots.run(to: argValue("--screenshots") ?? "docs/screenshots")
    }
    exit(0)
}

if CommandLine.arguments.contains("--selftest") {
    exit(MainActor.assumeIsolated { SelfTest.run() } ? 0 : 1)
}

TallyApp.main()
