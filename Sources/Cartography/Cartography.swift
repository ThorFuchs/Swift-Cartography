// SPDX-License-Identifier: Apache-2.0
@_exported import CartographyCore
@_exported import CartographyIO
@_exported import CartographyProjection
@_exported import CartographyNaturalEarth
@_exported import CartographyMap

/// Swift-Cartography: the map engine (map declarations drawn natively).
///
/// `Cartography` re-exports the geographic domain (`CartographyCore`), its
/// GeoJSON adapter (`CartographyIO`), the projection kernel
/// (`CartographyProjection`), the offline catalog decoder
/// (`CartographyNaturalEarth`) and map composition with SVG output
/// (`CartographyMap`). It embeds no data: link `CartographyStandard` or
/// `CartographyDetail` for a pack, and `MapDiagrams` for Swift-DiagramKit.
public enum Cartography {
    /// The name of this package.
    public static let packageName = "Swift-Cartography"
}
