// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ducp",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Ducp"),
        .testTarget(name: "DucpTests", dependencies: ["Ducp"])
    ]
)
