// swift-tools-version:5.9
import PackageDescription

// Platform-independent logic (geometry, trigger engine, narration text, content
// classification). No CoreLocation / UIKit here, so it can be unit-tested with
// `swift test` on a Mac or Linux without a simulator.
let package = Package(
    name: "RoadtripCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RoadtripCore", targets: ["RoadtripCore"]),
    ],
    targets: [
        .target(name: "RoadtripCore"),
        .testTarget(name: "RoadtripCoreTests", dependencies: ["RoadtripCore"]),
    ]
)
