// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RS500sToMIDI",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "RS500Core"),
        .executableTarget(name: "RS500sToMIDI", dependencies: ["RS500Core"]),
        .testTarget(name: "RS500CoreTests", dependencies: ["RS500Core"]),
    ]
)
