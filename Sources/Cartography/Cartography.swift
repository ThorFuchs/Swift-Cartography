// SPDX-License-Identifier: Apache-2.0
@_exported import CartographyCore
@_exported import CartographyIO
@_exported import CartographyProjection
@_exported import CartographyNaturalEarth
@_exported import CartographyMap
import DiagramKit

/// Swift-Cartography: the map engine (map declarations drawn natively).
///
/// `Cartography` re-exports the geographic domain (`CartographyCore`), its
/// GeoJSON adapter (`CartographyIO`), the projection kernel
/// (`CartographyProjection`) and the offline catalog decoder
/// (`CartographyNaturalEarth`). Rendering follows in SC05 (docs/qualification.md).
public enum Cartography {
    /// The name of this package.
    public static let packageName = "Swift-Cartography"
}
