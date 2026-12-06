// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AirTouch",
    defaultLocalization: "tr",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AirTouch", targets: ["AirTouchApp"]),
        .library(name: "AirTouchCore", targets: ["AirTouchCore"]),
        .library(name: "AirTouchSystem", targets: ["AirTouchSystem"])
    ],
    targets: [
        .target(
            name: "CMultitouchBridge",
            path: "Sources/CMultitouchBridge",
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags(["-Wall", "-Wextra", "-Werror"])
            ]
        ),
        .target(
            name: "AirTouchCore",
            dependencies: ["CMultitouchBridge"],
            path: "Sources/AirTouchCore"
        ),
        .target(
            name: "AirTouchSystem",
            dependencies: ["AirTouchCore", "CMultitouchBridge"],
            path: "Sources/AirTouchSystem"
        ),
        .executableTarget(
            name: "AirTouchApp",
            dependencies: ["AirTouchCore", "AirTouchSystem"],
            path: "Sources/AirTouchApp",
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "AirTouchCoreTests",
            dependencies: ["AirTouchCore", "CMultitouchBridge"],
            path: "Tests/AirTouchCoreTests"
        )
    ]
)
