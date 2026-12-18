// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

let package = Package(
    name: "Swift-AntV",
    // Swift-JSON needs macOS 15 and iOS 18; Swift-VectorKit's Rust bridge supports macOS and iOS.
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "AntV", targets: ["AntV"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", from: "0.1.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-JSON.git", from: "1.11.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.1.0"),
    ],
    targets: [
        .target(
            name: "AntV",
            dependencies: [
                .product(name: "JSON", package: "Swift-JSON"),
                .product(name: "VectorKit", package: "Swift-VectorKit"),
                .product(name: "DiagramKitWeb", package: "Swift-DiagramKit"),
                .product(name: "DiagramKitVector", package: "Swift-DiagramKit"),
            ],
            resources: [.copy("Resources/prelude.js"), .copy("Resources/host.js"), .copy("Resources/antv"), .copy("Resources/fonts")]
        ),
        .testTarget(name: "AntVTests", dependencies: ["AntV"]),
    ],
    swiftLanguageModes: [.v6]
)
