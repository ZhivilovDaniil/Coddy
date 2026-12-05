// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Coddy",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Coddy",
            path: "Sources/Coddy"
        )
    ]
)
