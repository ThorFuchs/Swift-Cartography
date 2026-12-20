// SPDX-License-Identifier: Apache-2.0
import CartographyCore

/// A namespaced, provider-qualified feature identity, e.g. `natural-earth/admin0:1159320379`.
///
/// Layers with a source identifier use `<namespace>:<id>`; geometry-only layers
/// (land, coastline) use `<namespace>/<detail>/<record>`, which is stable for
/// one pack but not across details or releases (see the field maps).
public struct FeatureID: Sendable, Hashable, Comparable, CustomStringConvertible {
    public let rawValue: String
    /// An identity from its string form.
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }
    public static func < (a: FeatureID, b: FeatureID) -> Bool { a.rawValue < b.rawValue }

    /// The identity of a source record in a namespace: `<namespace>:<sourceID>`.
    public init(namespace: String, sourceID: Int64) { rawValue = "\(namespace):\(sourceID)" }
}

/// A typed property value. Absent values are absent keys, never sentinels.
public enum PropertyValue: Sendable, Hashable, CustomStringConvertible {
    case string(String)
    case integer(Int64)
    case number(Double)

    public var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    public var integerValue: Int64? { if case .integer(let v) = self { v } else { nil } }
    /// Numbers and integers as `Double`.
    public var doubleValue: Double? {
        switch self {
        case .number(let v): v
        case .integer(let v): Double(v)
        case .string: nil
        }
    }

    public var description: String {
        switch self {
        case .string(let s): s
        case .integer(let v): String(v)
        case .number(let v): String(v)
        }
    }
}

/// One path part of a linear feature, with the source class of the record it came from
/// (a grouped river keeps `River` and `Lake Centerline` per part).
public struct CatalogPathPart: Sendable, Equatable {
    public let path: GeoPath
    public let featureClass: String?
}

/// Decoded feature geometry, validated by the CartographyCore constructors.
public enum CatalogGeometry: Sendable {
    case point(GeoPoint)
    case paths([CatalogPathPart])
    case place(Place)

    public var vertexCount: Int {
        switch self {
        case .point: 1
        case .paths(let parts): parts.reduce(0) { $0 + $1.path.vertices.count }
        case .place(let place): place.polygons.reduce(0) { $0 + $1.rings.reduce(0) { $0 + $1.vertices.count } }
        }
    }

    /// The same geometry as a general `GeoGeometry` value.
    public var geoGeometry: GeoGeometry {
        switch self {
        case .point(let p): .point(p)
        case .paths(let parts): parts.count == 1 ? .path(parts[0].path) : .multiPath(parts.map(\.path))
        case .place(let place): .place(place)
        }
    }
}

/// A catalog entity: identity, provenance, typed properties and geometry.
public struct CatalogFeature: Sendable {
    public let id: FeatureID
    /// The layer role, e.g. `admin0-countries`.
    public let layer: String
    /// Position of the feature in its layer (pack order).
    public let index: Int
    public let sourceID: Int64?
    /// Source record indices merged into this feature, in source order.
    public let sourceRecords: [Int]
    public let properties: [String: PropertyValue]
    public let geometry: CatalogGeometry

    /// `names.label`: the provider's display name.
    public var label: String? { properties["names.label"]?.stringValue }

    /// The localized name for a BCP 47 tag stored by the pack (e.g. `de`, `zh-Hans`).
    /// Never falls back to another language; that is the caller's policy.
    public func localizedName(_ tag: String) -> String? { properties["names.localized.\(tag)"]?.stringValue }

    /// The BCP 47 tags with a localized name, sorted.
    public var localizedTags: [String] {
        properties.keys.compactMap { $0.hasPrefix("names.localized.") ? String($0.dropFirst(16)) : nil }.sorted()
    }

    /// The provider's label anchor candidate (admin0), not a centroid.
    public var labelAnchor: GeoCoordinate? {
        guard let lon = properties["labelAnchor.longitude"]?.doubleValue,
              let lat = properties["labelAnchor.latitude"]?.doubleValue else { return nil }
        return try? GeoCoordinate(longitude: lon, latitude: lat)
    }

    /// `featureClass`: the provider's classification, preserved verbatim.
    public var featureClass: String? { properties["featureClass"]?.stringValue }
}

/// A name-index hit.
public struct NameMatch: Sendable, Hashable {
    public let name: String
    /// The property the name came from, e.g. `names.label` or `names.localized.de`.
    public let key: String
    public let layer: String
    public let featureIndex: Int
}
