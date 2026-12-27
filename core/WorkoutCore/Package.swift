// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WorkoutCore",
    products: [.library(name: "WorkoutCore", targets: ["WorkoutCore"])],
    targets: [
        .target(name: "WorkoutCore"),
        .testTarget(name: "WorkoutCoreTests", dependencies: ["WorkoutCore"])
    ]
)
