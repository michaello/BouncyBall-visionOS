// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "BouncyBallCore",
    platforms: [
        .macOS(.v15),
        .iOS(.v26),
        .visionOS(.v26),
        .watchOS(.v26)
    ],
    products: [
        .library(name: "BouncyBallCore", targets: ["BouncyBallCore"])
    ],
    targets: [
        .target(name: "BouncyBallCore"),
        .testTarget(
            name: "BouncyBallCoreTests",
            dependencies: ["BouncyBallCore"]
        )
    ]
)
