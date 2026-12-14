// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ServerDock",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ServerDockCore", targets: ["ServerDockCore"])
    ],
    targets: [
        .target(
            name: "ServerDockCore",
            path: "ServerDockCore"
        ),
        .testTarget(
            name: "ServerDockCoreTests",
            dependencies: ["ServerDockCore"],
            path: "Tests/ServerDockCoreTests"
        )
    ]
)
