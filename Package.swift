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
        // Native projection kernel (SC02).
        .library(name: "CartographyProjection", targets: ["CartographyProjection"]),
        // Offline catalog decoder and feature store (SC04). Data-free: the
        // Standard/Detail resource products follow in SC07.
        .library(name: "CartographyNaturalEarth", targets: ["CartographyNaturalEarth"]),
        // Map declarations, resolver, planar scene and SVG (SC05).
        .library(name: "CartographyMap", targets: ["CartographyMap"]),
        .executable(name: "cartography-pack", targets: ["cartography-pack"]),
        .executable(name: "cartography-map", targets: ["cartography-map"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", from: "0.2.0"),
    ],
    targets: [
        // SC01: coordinates, finite geometry, bounds, diagnostics. Pure Swift.
        .target(name: "CartographyCore"),
        // SC01: strict JSON reader and the RFC 7946 GeoJSON adapter.
        .target(name: "CartographyIO", dependencies: ["CartographyCore"]),
        // SC02: rotation, antimeridian/horizon/viewport clipping, adaptive resampling, fitting.
        .target(name: "CartographyProjection", dependencies: ["CartographyCore"]),
        // SC04: pack format decoder (docs/pack-format.md) and provider-neutral feature store.
        .target(name: "CartographyNaturalEarth", dependencies: ["CartographyCore", "CartographyIO"]),
        // SC05: MapRequest/MapSpec, presets, resolver, planar scene, SVG adapter.
        .target(name: "CartographyMap", dependencies: ["CartographyCore", "CartographyIO", "CartographyProjection", "CartographyNaturalEarth"]),
        // SC04: verifies a compiled pack against its receipt and measures load cost.
        .executableTarget(name: "cartography-pack", dependencies: ["CartographyNaturalEarth"]),
        // SC05: renders a MapRequest JSON against a pack to SVG.
        .executableTarget(name: "cartography-map", dependencies: ["CartographyMap", "CartographyNaturalEarth"]),
        .target(name: "Cartography", dependencies: [
            "CartographyCore", "CartographyIO", "CartographyProjection", "CartographyNaturalEarth", "CartographyMap",
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
        ]),
        .testTarget(name: "CartographyCoreTests", dependencies: ["CartographyCore"]),
        .testTarget(name: "CartographyIOTests", dependencies: ["CartographyIO", "CartographyCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "CartographyProjectionTests", dependencies: ["CartographyProjection", "CartographyIO", "CartographyCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "CartographyNaturalEarthTests", dependencies: ["CartographyNaturalEarth", "CartographyIO", "CartographyCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "CartographyMapTests", dependencies: ["CartographyMap", "CartographyNaturalEarth", "CartographyIO", "CartographyCore"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "CartographyTests", dependencies: ["Cartography"]),
    ],
    swiftLanguageModes: [.v6]
)
