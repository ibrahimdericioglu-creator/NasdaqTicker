// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NasdaqTicker",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "NasdaqTicker",
            targets: ["NasdaqTicker"]
        )
    ],
    targets: [
        .executableTarget(
            name: "NasdaqTicker",
            path: "Sources/NasdaqTicker"
        )
    ]
)
