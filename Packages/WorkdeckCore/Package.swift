// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WorkdeckCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "WorkdeckCore", targets: ["WorkdeckCore"]),
    ],
    targets: [
        .target(name: "WorkdeckCore"),
        .testTarget(
            name: "WorkdeckCoreTests",
            dependencies: ["WorkdeckCore"]
        ),
    ]
)
