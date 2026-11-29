// swift-tools-version:5.10
// Player : lecteur radio (puis albums et podcasts) pour macOS 14 Sonoma et versions suivantes.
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
