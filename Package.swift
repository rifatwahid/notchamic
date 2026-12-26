// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Notchamic",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1"),
    ],
    targets: [
        .executableTarget(
            name: "Notchamic",
            path: "Sources/Notchamic"
        ),
        // A program of its own, see its main.swift. `scripts/build.sh` puts it into the app.
        .executableTarget(
            name: "NotchamicUpdater",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/NotchamicUpdater",
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
    ]
)
