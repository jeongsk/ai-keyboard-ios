// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "bench",
    platforms: [.macOS("27.0")],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "bench", dependencies: [.product(name: "LanguageDetector", package: "LanguageDetector")])]
)
