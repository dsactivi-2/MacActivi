// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacActivi",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "MacActiviCore"),
        .executableTarget(
            name: "MacActivi",
            dependencies: ["MacActiviCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "MacActiviCoreTests", dependencies: ["MacActiviCore", "MacActivi"]),
    ]
)
