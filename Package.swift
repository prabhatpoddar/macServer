// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ServerCTL",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ServerCTL", targets: ["ServerCTL"])
    ],
    targets: [
        .executableTarget(
            name: "ServerCTL",
            path: "Sources/ServerCTL"
        )
    ],
    swiftLanguageVersions: [.v5]
)
