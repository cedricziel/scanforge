// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScanForgeCore",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "ScanForgeCore", targets: ["ScanForgeCore"]),
        .executable(name: "scanforge", targets: ["scanforge"]),
    ],
    targets: [
        .target(name: "ScanForgeCore"),
        .executableTarget(name: "scanforge", dependencies: ["ScanForgeCore"]),
        .testTarget(name: "ScanForgeCoreTests", dependencies: ["ScanForgeCore"]),
    ]
)
