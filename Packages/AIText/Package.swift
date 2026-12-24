// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AIText",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "AIText", targets: ["AIText"])],
    targets: [
        .target(name: "AIText"),
        .testTarget(name: "AITextTests", dependencies: ["AIText"]),
    ]
)
