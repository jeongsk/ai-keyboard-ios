// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Suggester",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "Suggester", targets: ["Suggester"]),
        // 시험과 측정에만 쓴다. 앱은 링크하지 않는다.
        .library(name: "SlideSimulator", targets: ["SlideSimulator"]),
    ],
    targets: [
        .target(name: "Suggester", resources: [.copy("Data")]),
        .target(name: "SlideSimulator", dependencies: ["Suggester"]),
        .testTarget(name: "SuggesterTests", dependencies: ["Suggester", "SlideSimulator"]),
    ]
)
