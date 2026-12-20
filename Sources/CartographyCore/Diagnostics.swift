// SPDX-License-Identifier: Apache-2.0

/// Why a coordinate or geometry was rejected.
///
/// Construction never repairs input: an invalid value is an error, not a
/// silently corrected geometry (SC01, docs/qualification.md §3).
public enum GeoError: Error, Sendable, Equatable, CustomStringConvertible {
    /// A longitude or latitude was NaN or infinite.
    case nonFinite(GeoAxis)
    /// Latitude outside [-90, 90] degrees.
    case latitudeOutOfRange(Double)
    /// Longitude outside [-180, 180] degrees. Use `Longitude(wrapping:)` to wrap explicitly.
    case longitudeOutOfRange(Double)
    /// A path or ring has fewer positions than its kind needs.
    case tooFewVertices(required: Int, found: Int)
    /// A ring's last position does not repeat its first. Rings are never closed implicitly.
    case ringNotClosed
    /// Two consecutive positions are the same point under the edge model.
    case duplicateVertex(index: Int)
    /// Two consecutive positions are (nearly) antipodal: the great-circle edge between them is ambiguous.
    case antipodalEdge(index: Int)
    /// A ring encloses no area under its edge model.
    case degenerateRing
    /// A ring runs the wrong way for its role (interior must lie to the left of every ring).
    case ringOrientation(ring: Int)
    /// Parts of one geometry use different edge models.
    case mixedEdgeInterpolation
    /// A multi-part value must have at least one part (use `Place.empty` for no area).
    case emptyParts
    /// A configured bound on vertices, parts or nesting was exceeded.
    case limitExceeded(GeometryLimits.Bound, limit: Int)
    /// An areal geometry is not simple or its rings are not nested properly (see ``TopologyIssue``).
    case invalidTopology(TopologyIssue)

    public var description: String {
        switch self {
        case .nonFinite(let axis): "\(axis) is not finite"
        case .latitudeOutOfRange(let v): "latitude \(v) is outside [-90, 90]"
        case .longitudeOutOfRange(let v): "longitude \(v) is outside [-180, 180]"
        case .tooFewVertices(let required, let found): "needs at least \(required) positions, found \(found)"
        case .ringNotClosed: "ring is not closed (last position must repeat the first)"
        case .duplicateVertex(let i): "position \(i) repeats position \(i - 1)"
        case .antipodalEdge(let i): "positions \(i - 1) and \(i) are antipodal; the great-circle edge is ambiguous"
        case .degenerateRing: "ring encloses no area"
        case .ringOrientation(let ring): "ring \(ring) runs the wrong way for its role"
        case .mixedEdgeInterpolation: "parts use different edge models"
        case .emptyParts: "a multi-part geometry needs at least one part"
        case .limitExceeded(let bound, let limit): "\(bound) exceeds the limit of \(limit)"
        case .invalidTopology(let issue): "invalid topology: \(issue)"
        }
    }
}

/// The axis a coordinate error refers to.
public enum GeoAxis: String, Sendable, Equatable {
    case longitude, latitude
}

/// Bounds on the work a single geometry may cause (SC01 finite geometry profile).
///
/// The defaults admit every Natural Earth 1:10m baseline layer with room to
/// spare; callers handling untrusted input can tighten them.
public struct GeometryLimits: Sendable, Equatable {
    /// Names the limit a geometry exceeded (see ``GeoError/limitExceeded(_:limit:)``).
    public enum Bound: String, Sendable, Equatable {
        case verticesPerPart = "vertices per part"
        case partsPerGeometry = "parts per geometry"
        case totalVertices = "total vertices"
        case nestingDepth = "nesting depth"
    }

    public var verticesPerPart: Int
    public var partsPerGeometry: Int
    public var totalVertices: Int
    public var nestingDepth: Int

    /// Limits with the given bounds; the defaults are ``standard``.
    public init(verticesPerPart: Int = 2_000_000, partsPerGeometry: Int = 200_000,
                totalVertices: Int = 20_000_000, nestingDepth: Int = 8) {
        self.verticesPerPart = verticesPerPart
        self.partsPerGeometry = partsPerGeometry
        self.totalVertices = totalVertices
        self.nestingDepth = nestingDepth
    }

    public static let standard = GeometryLimits()
}
