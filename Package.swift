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
        // Geographic domain and GeoJSON only: no DiagramKit, no data.
        .library(name: "CartographyCore", targets: ["CartographyCore", "CartographyIO"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", from: "0.2.0"),
    ],
    targets: [
        // SC01: coordinates, finite geometry, bounds, diagnostics. Pure Swift.
        .target(name: "CartographyCore"),
        // SC01: strict JSON reader and the RFC 7946 GeoJSON adapter.
        .target(name: "CartographyIO", dependencies: ["CartographyCore"]),
        .target(name: "Cartography", dependencies: [
            "CartographyCore", "CartographyIO",
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        ]),
        .testTarget(name: "CartographyCoreTests", dependencies: ["CartographyCore"]),
        .testTarget(name: "CartographyIOTests", dependencies: ["CartographyIO", "CartographyCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "CartographyTests", dependencies: ["Cartography"]),
    ],
    swiftLanguageModes: [.v6]
)
