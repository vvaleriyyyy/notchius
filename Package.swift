// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Notchius",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Notchius",
            path: "Sources/Notchius",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
