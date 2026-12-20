// swift-tools-version: 6.0
// SC07 consumer check: an app that uses the engine with its own data and no pack.
import PackageDescription

let package = Package(
    name: "CodeOnly",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "Swift-Cartography", path: "../../..")],
    targets: [
        .executableTarget(name: "CodeOnly", dependencies: [
            .product(name: "CartographyMap", package: "Swift-Cartography"),
        ]),
    ]
)
