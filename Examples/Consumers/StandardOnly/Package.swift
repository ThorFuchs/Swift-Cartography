// swift-tools-version: 6.0
// SC07 consumer check: an app that links only the Standard data product.
import PackageDescription

let package = Package(
    name: "StandardOnly",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "Swift-Cartography", path: "../../..")],
    targets: [
        .executableTarget(name: "StandardOnly", dependencies: [
            .product(name: "CartographyMap", package: "Swift-Cartography"),
            .product(name: "CartographyStandard", package: "Swift-Cartography"),
        ]),
    ]
)
