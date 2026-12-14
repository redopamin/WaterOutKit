// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WaterOutKit",
    platforms: [.iOS(.v13), .macOS(.v10_15)],
    products: [
        .library(name: "WaterOutKit", targets: ["WaterOutKit"])
    ],
    targets: [
        .target(name: "WaterOutKit"),
        .testTarget(name: "WaterOutKitTests", dependencies: ["WaterOutKit"])
    ]
)
