// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Coddy",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Coddy",
            path: "Sources/Coddy"
        ),
        // Крошечная программа для хуков Claude Code: передаёт событие в Coddy и сразу выходит.
        .executableTarget(
            name: "coddy-event",
            path: "Sources/CoddyEvent"
        ),
    ]
)
