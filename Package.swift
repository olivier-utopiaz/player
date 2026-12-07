// swift-tools-version:5.10
// Player: radio player (then albums and podcasts) for macOS 14 Sonoma and later.
import PackageDescription

let package = Package(
    name: "Player",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Player",
            path: "Sources/Player"
        )
    ]
)
