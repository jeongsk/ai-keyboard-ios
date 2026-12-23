// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Suggester",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Suggester", targets: ["Suggester"])],
    targets: [
        .target(name: "Suggester", resources: [.copy("Data")]),
        .testTarget(name: "SuggesterTests", dependencies: ["Suggester"]),
    ]
)
