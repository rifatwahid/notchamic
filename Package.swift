// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Notchamic",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Notchamic",
            path: "Sources/Notchamic"
        )
    ]
)
