// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "metered",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "metered", targets: ["metered"])
    ],
    targets: [
        .executableTarget(
            name: "metered",
            path: "Sources/metered"
        ),
        .testTarget(
            name: "meteredTests",
            dependencies: ["metered"],
            path: "Tests/meteredTests"
        )
    ]
)
