import SwiftUI

// `swift run Hard75 --snapshot snapshots` renders every prototype variant to PNG and exits.
if CommandLine.arguments.contains("--snapshot") {
    MainActor.assumeIsolated {
        Snapshot.run(to: argValue("--snapshot") ?? "snapshots")
    }
    exit(0)
}

Hard75App.main()
