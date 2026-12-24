// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lunely",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Lunely"),
        .testTarget(name: "LunelyTests", dependencies: ["Lunely"])
    ]
)
