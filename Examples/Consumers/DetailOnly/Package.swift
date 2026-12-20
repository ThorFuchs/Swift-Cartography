// swift-tools-version: 6.0
// SC07 consumer check: an app that links only the Detail data product.
import PackageDescription

let package = Package(
    name: "DetailOnly",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "Swift-Cartography", path: "../../..")],
    targets: [
        .executableTarget(name: "DetailOnly", dependencies: [
            .product(name: "CartographyMap", package: "Swift-Cartography"),
            .product(name: "CartographyDetail", package: "Swift-Cartography"),
        ]),
    ]
)
