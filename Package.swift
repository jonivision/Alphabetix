// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AlphabetixCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AlphabetixCore", path: "Core"),
        .testTarget(name: "CalendarTests", dependencies: ["AlphabetixCore"], path: "Tests")
    ]
)
