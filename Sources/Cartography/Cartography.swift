// SPDX-License-Identifier: Apache-2.0
@_exported import CartographyCore
@_exported import CartographyIO
@_exported import CartographyProjection
import DiagramKit

/// Swift-Cartography: the map engine (map declarations drawn natively).
///
/// `Cartography` re-exports the geographic domain (`CartographyCore`), its
/// GeoJSON adapter (`CartographyIO`) and the projection kernel
/// (`CartographyProjection`). Catalogue and rendering modules follow in later
/// waves (docs/qualification.md).
public enum Cartography {
    /// The name of this package.
    public static let packageName = "Swift-Cartography"
}
