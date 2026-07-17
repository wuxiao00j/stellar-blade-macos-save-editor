// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "EVETrainer",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TrainerCore", targets: ["TrainerCore"]),
        .executable(name: "EVETrainer", targets: ["EVETrainer"]),
    ],
    targets: [
        .target(name: "TrainerCore"),
        .executableTarget(name: "EVETrainer", dependencies: ["TrainerCore"]),
        .testTarget(name: "TrainerCoreTests", dependencies: ["TrainerCore"]),
    ]
)
