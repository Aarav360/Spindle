// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Spindle",
    platforms: [.macOS(.v14)],
    targets: [
        // Logic with no UI: reading Kaset, parsing its JSON, deciding when to poll.
        .target(name: "SpindleCore"),
        // The menu bar app and desktop windows.
        .executableTarget(name: "Spindle", dependencies: ["SpindleCore"]),
        .testTarget(name: "SpindleCoreTests", dependencies: ["SpindleCore"]),
    ]
)
