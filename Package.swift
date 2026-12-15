// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Turntable",
    platforms: [.macOS(.v14)],
    targets: [
        // Logic with no UI: reading Kaset, parsing its JSON, deciding when to poll.
        .target(name: "TurntableCore"),
        // The menu bar app and desktop windows.
        .executableTarget(name: "Turntable", dependencies: ["TurntableCore"]),
        .testTarget(name: "TurntableCoreTests", dependencies: ["TurntableCore"]),
    ]
)
