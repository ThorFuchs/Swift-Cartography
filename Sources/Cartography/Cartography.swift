// SPDX-License-Identifier: Apache-2.0
@_exported import CartographyCore
@_exported import CartographyIO
import DiagramKit

/// Swift-Cartography: the map engine (map declarations drawn natively).
///
/// `Cartography` re-exports the geographic domain (`CartographyCore`) and its
/// GeoJSON adapter (`CartographyIO`). Projection, catalogue and rendering
/// modules follow in later waves (docs/qualification.md).
public enum Cartography {
    /// The name of this package.
    public static let packageName = "Swift-Cartography"
}
