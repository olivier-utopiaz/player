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
        ),
        // Automated tests of the Mac app's logic (`swift test` or `./build.sh test`). Not part of Player.app.
        .testTarget(
            name: "PlayerTests",
            dependencies: ["Player"],
            path: "Tests/PlayerTests"
        )
    ]
)
