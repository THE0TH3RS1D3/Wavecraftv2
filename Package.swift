// swift-tools-version: 5.9
import PackageDescription

// This package exposes the platform-neutral core of Wavecraft so its editing
// logic can be tested from the command line. The iOS app itself is built from
// Wavecraft.xcodeproj with Xcode.
let package = Package(
    name: "WavecraftCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .library(name: "WavecraftCore", targets: ["WavecraftCore"])
    ],
    targets: [
        .target(
            name: "WavecraftCore",
            path: "Wavecraft/Core"
        ),
        .testTarget(
            name: "WavecraftCoreTests",
            dependencies: ["WavecraftCore"],
            path: "Tests/WavecraftCoreTests"
        )
    ]
)
