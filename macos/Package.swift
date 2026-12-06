// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Linkage",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LinkageCore", targets: ["LinkageCore"]),
        .executable(name: "Linkage", targets: ["LinkageApp"])
    ],
    targets: [
        .target(
            name: "LinkageCore",
            path: "Sources/LinkageCore"
        ),
        .executableTarget(
            name: "LinkageApp",
            dependencies: ["LinkageCore"],
            path: "Sources/LinkageApp"
        ),
        .executableTarget(
            name: "LinkageCoreTests",
            dependencies: ["LinkageCore"],
            path: "Tests/LinkageCoreTests"
        )
    ]
)
