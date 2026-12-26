// swift-tools-version:6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "RealityKitContent",
    platforms: [
        .visionOS(.v26),
        .macOS(.v15),
        .iOS(.v26)
    ],
    products: [
        // Products define the executables and libraries a package produces, and make them visible to other packages.
        .library(
            name: "RealityKitContent",
            targets: ["RealityKitContent"]),
        .library(
            name: "TableTennisPresentation",
            targets: ["TableTennisPresentation"]),
        .executable(
            name: "TableTennisVisualLab",
            targets: ["TableTennisVisualLab"]),
    ],
    dependencies: [
        // Dependencies declare other packages that this package depends on.
        // .package(url: /* package url */, from: "1.0.0"),
    ],
    targets: [
        // Targets are the basic building blocks of a package. A target can define a module or a test suite.
        // Targets can depend on other targets in this package, and on products in packages this package depends on.
        .target(
            name: "RealityKitContent",
            dependencies: [],
            resources: [
                .process("RealityKitContent.rkassets")
            ],
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]),
        .target(
            name: "TableTennisPresentation",
            dependencies: ["RealityKitContent"],
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]),
        .executableTarget(
            name: "TableTennisVisualLab",
            dependencies: ["TableTennisPresentation"],
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]),
        .executableTarget(
            name: "RallyCapture",
            dependencies: ["TableTennisPresentation", "RealityKitContent"]),
        .testTarget(
            name: "TableTennisPresentationTests",
            dependencies: ["TableTennisPresentation"],
            swiftSettings: [
                .enableUpcomingFeature("MemberImportVisibility")
            ]),
    ]
)
