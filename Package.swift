// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PiUtility",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../PinoutKit")],
    targets: [
        .executableTarget(name: "PiUtility", dependencies: ["PinoutKit"], resources: [.copy("Languages")]),
        .testTarget(name: "PiUtilityTests", dependencies: ["PiUtility"]),
    ]
)
