// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TextEncoder",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TextEncoder", targets: ["TextEncoder"]),
        .library(name: "TextEncoderCore", targets: ["TextEncoderCore"]),
    ],
    targets: [
        .target(name: "TextEncoderCore"),
        .executableTarget(
            name: "TextEncoder",
            dependencies: ["TextEncoderCore"]
        ),
        .testTarget(
            name: "TextEncoderCoreTests",
            dependencies: ["TextEncoderCore"]
        ),
    ]
)
