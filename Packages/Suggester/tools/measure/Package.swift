// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "measure",
    platforms: [.macOS("27.0")],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "measure", dependencies: [.product(name: "Suggester", package: "Suggester")]),
        .executableTarget(name: "slide", dependencies: [.product(name: "Suggester", package: "Suggester"),
                                                        .product(name: "SlideSimulator", package: "Suggester")]),
    ]
)
