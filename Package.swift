// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PerformanceCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PerformanceCore", targets: ["PerformanceCore"])],
    targets: [
        .target(name: "PerformanceCore"),
        .testTarget(name: "PerformanceCoreTests", dependencies: ["PerformanceCore"])
    ]
)
