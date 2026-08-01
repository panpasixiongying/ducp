// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ducp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Ducp"),
        .testTarget(name: "DucpTests", dependencies: ["Ducp"])
    ]
)
