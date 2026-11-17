// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Project-Info",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "Project-Info",
            targets: ["Project_Info"]
        ),
        .executable(
            name: "project-info",
            targets: ["ProjectInfoCLI"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        // Core analysis: language detection, line counting, project scanning.
        .target(
            name: "Project_Info",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
        ),
        // Command line front end.
        .executableTarget(
            name: "ProjectInfoCLI",
            dependencies: [
                "Project_Info",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
        ),
        .testTarget(
            name: "Project_InfoTests",
            dependencies: ["Project_Info"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
        ),
    ]
)
