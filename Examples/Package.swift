// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WaterOutExamples",
    platforms: [.macOS(.v10_15)],
    dependencies: [.package(name: "WaterOutKit", path: "..")],
    targets: [
        .executableTarget(
            name: "InspectTone",
            dependencies: [.product(name: "WaterOutKit", package: "WaterOutKit")]
        )
    ]
)
