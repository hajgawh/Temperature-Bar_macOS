// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TemperatureBar",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "TempBarKit"),
        .executableTarget(
            name: "TemperatureBar",
            dependencies: ["TempBarKit"],
            path: "Sources/TemperatureBar"
        ),
        .executableTarget(
            name: "TempBarPreview",
            dependencies: ["TempBarKit"],
            path: "Sources/TempBarPreview"
        ),
        .testTarget(
            name: "TempBarKitTests",
            dependencies: ["TempBarKit"]
        ),
    ]
)
