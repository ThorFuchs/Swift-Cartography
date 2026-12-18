// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-Cartography is the map engine (map declarations drawn natively).
// Like every engine it sits above Swift-DiagramKit:
//
//   Swift-Fonts → Swift-Typography ─┐
//                 Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
let package = Package(
    name: "Swift-Cartography",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "Cartography", targets: ["Cartography"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", from: "0.1.0"),
    ],
    targets: [
        .target(name: "Cartography", dependencies: [
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        ]),
        .testTarget(name: "CartographyTests", dependencies: ["Cartography"]),
    ],
    swiftLanguageModes: [.v6]
)
