// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Suggester",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "Suggester", targets: ["Suggester"]),
        // 키 경계 보정. 앱의 타자 연습도 링크해, 큰 추천 표와 따로 둔다.
        .library(name: "KeyOdds", targets: ["KeyOdds"]),
        // 시험과 측정에만 쓴다. 앱은 링크하지 않는다.
        .library(name: "SlideSimulator", targets: ["SlideSimulator"]),
    ],
    targets: [
        .target(name: "Suggester", resources: [.copy("Data")]),
        .target(name: "KeyOdds", resources: [.copy("Data")]),
        .target(name: "SlideSimulator", dependencies: ["Suggester"]),
        .testTarget(name: "SuggesterTests", dependencies: ["Suggester", "SlideSimulator"]),
        .testTarget(name: "KeyOddsTests", dependencies: ["KeyOdds"]),
    ]
)
