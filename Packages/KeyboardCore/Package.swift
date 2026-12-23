// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KeyboardCore",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "KeyboardCore", targets: ["KeyboardCore"])],
    targets: [
        .target(name: "KeyboardCore"),
        .testTarget(name: "KeyboardCoreTests", dependencies: ["KeyboardCore"]),
    ]
)
