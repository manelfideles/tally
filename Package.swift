// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Hard75",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Hard75", path: "Sources/Hard75")
    ]
)
