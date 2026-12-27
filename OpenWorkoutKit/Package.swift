// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenWorkoutKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "OpenWorkoutKit", targets: ["OpenWorkoutKit"])],
    targets: [
        .target(name: "OpenWorkoutKit", resources: [.copy("Resources/engine.js")]),
        .testTarget(name: "OpenWorkoutKitTests", dependencies: ["OpenWorkoutKit"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5]
)
