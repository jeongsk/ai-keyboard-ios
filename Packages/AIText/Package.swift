// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AIText",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "AIText", targets: ["AIText"])],
    // 시험만 Suggester의 낱말 맞춤법 규칙을 함께 본다. AIText는 링크하지 않는다.
    dependencies: [.package(path: "../Suggester")],
    targets: [
        .target(name: "AIText"),
        .testTarget(name: "AITextTests", dependencies: ["AIText", "Suggester"]),
    ]
)
