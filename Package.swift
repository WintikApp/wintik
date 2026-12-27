// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Launcher",
    defaultLocalization: "en",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "LauncherKit"),
        .executableTarget(name: "Launcher", dependencies: ["LauncherKit"]),
        .executableTarget(name: "Cleaner", dependencies: ["LauncherKit"]),
        .testTarget(name: "LauncherKitTests", dependencies: ["LauncherKit"]),
    ],
    swiftLanguageModes: [.v5]
)
