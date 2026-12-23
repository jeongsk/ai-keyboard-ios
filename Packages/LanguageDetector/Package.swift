// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LanguageDetector",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "LanguageDetector", targets: ["LanguageDetector"])],
    targets: [
        .target(name: "LanguageDetector", resources: [.copy("Data")]),
        .testTarget(name: "LanguageDetectorTests", dependencies: ["LanguageDetector"], resources: [.copy("Fixtures")]),
    ]
)
