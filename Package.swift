// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SkyREA",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "SkyREACore"),
        .executableTarget(
            name: "SkyREA",
            dependencies: ["SkyREACore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SkyREACoreTests", dependencies: ["SkyREACore", "SkyREA"]),
    ]
)
