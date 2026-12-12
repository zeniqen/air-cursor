// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AirCursorCore",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "AirCursorCore",
            targets: ["AirCursorCore"]
        )
    ],
    targets: [
        .target(
            name: "AirCursorCore"
        ),
        .testTarget(
            name: "AirCursorCoreTests",
            dependencies: ["AirCursorCore"]
        )
    ]
)
