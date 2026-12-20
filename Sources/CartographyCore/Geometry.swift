// SPDX-License-Identifier: Apache-2.0

/// How consecutive positions of a path or ring are connected.
///
/// The edge model is part of geometry semantics and never reinterpreted
/// silently (docs/architecture.md §2).
public enum EdgeInterpolation: String, Sendable, Hashable, CaseIterable {
    /// Straight in the longitude/latitude plane, as in RFC 7946 and shapefiles.
    /// An edge from 170° to -170° runs east→west across 0°, not across the antimeridian.
    case coordinateLinear
    /// The shorter great-circle arc on the sphere (D3-Geo convention).
    case greatCircle
}

/// A zero-dimensional position. Not a city, symbol or footprint.
public struct GeoPoint: Sendable, Hashable {
    public let coordinate: GeoCoordinate
    /// A point at `coordinate`.
    public init(_ coordinate: GeoCoordinate) { self.coordinate = coordinate }
}

/// An ordered, open or closed sequence of at least two positions with a declared edge model.
///
/// A closed path is still a line, never a filled area; use `GeoRing` and
/// `GeoPolygon` for areas. Equality is structural.
public struct GeoPath: Sendable, Equatable {
    public let vertices: [GeoCoordinate]
    public let edges: EdgeInterpolation

    /// A path through `vertices` (at least two), validated against `limits`.
    public init(_ vertices: [GeoCoordinate], edges: EdgeInterpolation,
                limits: GeometryLimits = .standard) throws(GeoError) {
        try validateChain(vertices, edges: edges, minimum: 2, limits: limits)
        self.vertices = vertices
        self.edges = edges
    }

    /// Whether the last position repeats the first.
    public var isClosed: Bool { vertices.count > 2 && vertices.first == vertices.last }
}

/// A closed ring: the last position repeats the first (exactly for
/// coordinate-linear edges; as the same point on the sphere for great-circle edges).
///
/// A ring has no role of its own; `GeoPolygon` gives it one (shell or hole).
/// Its traversal direction matters: the region a ring bounds lies to the
/// **left** of the direction of travel.
public struct GeoRing: Sendable, Equatable {
    /// Positions including the closing repeat of the first one.
    public let vertices: [GeoCoordinate]
    public let edges: EdgeInterpolation

    /// Validates an explicitly closed ring (at least four positions, three of them distinct).
    public init(_ vertices: [GeoCoordinate], edges: EdgeInterpolation,
                limits: GeometryLimits = .standard) throws(GeoError) {
        guard vertices.count >= 4 else { throw .tooFewVertices(required: 4, found: vertices.count) }
        // Closure means the same position in the lon/lat plane, or the same point on the sphere.
        let closed = edges == .greatCircle ? vertices[0].isSamePoint(as: vertices[vertices.count - 1]) : vertices.first == vertices.last
        guard closed else { throw .ringNotClosed }
        try validateChain(vertices, edges: edges, minimum: 4, limits: limits)
        self.vertices = vertices
        self.edges = edges
        switch edges {
        case .coordinateLinear:
            if planarSignedArea == 0 { throw .degenerateRing }
        case .greatCircle:
            let area = sphericalAreaLeft
            if area < 1e-14 || area > 4 * .pi - 1e-14 { throw .degenerateRing }
        }
    }

    /// Closes an open sequence by repeating its first position, then validates.
    public static func closing(_ open: [GeoCoordinate], edges: EdgeInterpolation,
                               limits: GeometryLimits = .standard) throws(GeoError) -> GeoRing {
        guard let first = open.first else { throw .tooFewVertices(required: 4, found: 0) }
        return try GeoRing(open.last == first ? open : open + [first], edges: edges, limits: limits)
    }

    /// The same ring traversed the other way (which swaps the bounded region).
    public var reversed: GeoRing {
        GeoRing(unchecked: vertices.reversed(), edges: edges)
    }

    init(unchecked vertices: [GeoCoordinate], edges: EdgeInterpolation) {
        self.vertices = vertices
        self.edges = edges
    }

    /// Signed shoelace area in square degrees of the longitude/latitude plane:
    /// positive when counter-clockwise (east = +x, north = +y).
    ///
    /// Meaningful as an orientation test for coordinate-linear rings only.
    public var planarSignedArea: Double {
        var sum = 0.0
        for i in 0..<(vertices.count - 1) {
            let a = vertices[i], b = vertices[i + 1]
            sum += a.longitude.degrees * b.latitude.degrees - b.longitude.degrees * a.latitude.degrees
        }
        return sum / 2
    }

    /// Area in steradians of the region to the left of the ring when its
    /// edges are great-circle arcs, in (0, 4π).
    public var sphericalAreaLeft: Double { Spherical.ringAreaLeft(vertices) }
}

/// An area bounded by one shell and zero or more holes, sharing one edge model.
///
/// Convention (interior-left): the polygon's interior lies to the left of the
/// shell and of every hole. For coordinate-linear rings this is RFC 7946
/// winding: shells counter-clockwise, holes clockwise. Ring roles come from
/// position (shell first), never from winding; decoders convert their source
/// convention explicitly (see `GeoPolygon.orienting`).
///
/// Construction checks orientation, not topology: self-intersection, crossing
/// rings and hole containment are checked on request with
/// ``topologyIssues(limit:)`` or ``validateTopology()``, so that admitted
/// source data with known defects can still be read and reported.
public struct GeoPolygon: Sendable, Equatable {
    public let shell: GeoRing
    public let holes: [GeoRing]

    public var edges: EdgeInterpolation { shell.edges }
    public var rings: [GeoRing] { [shell] + holes }

    /// Validates edge model consistency and, for coordinate-linear rings, the interior-left orientation.
    public init(shell: GeoRing, holes: [GeoRing] = [], limits: GeometryLimits = .standard) throws(GeoError) {
        guard holes.count + 1 <= limits.partsPerGeometry else {
            throw .limitExceeded(.partsPerGeometry, limit: limits.partsPerGeometry)
        }
        for hole in holes where hole.edges != shell.edges { throw .mixedEdgeInterpolation }
        if shell.edges == .coordinateLinear {
            if shell.planarSignedArea < 0 { throw .ringOrientation(ring: 0) }
            for (i, hole) in holes.enumerated() where hole.planarSignedArea > 0 {
                throw .ringOrientation(ring: i + 1)
            }
        }
        self.shell = shell
        self.holes = holes
    }

    /// Builds a coordinate-linear polygon from rings whose roles are known
    /// (shell first) but whose winding follows another convention, reversing
    /// rings as needed. Returns the polygon and the indices of reversed rings so
    /// the caller can report them.
    public static func orienting(shell: GeoRing, holes: [GeoRing] = [],
                                 limits: GeometryLimits = .standard) throws(GeoError) -> (GeoPolygon, reversed: [Int]) {
        guard shell.edges == .coordinateLinear else { throw .mixedEdgeInterpolation }
        var reversed: [Int] = []
        let s = shell.planarSignedArea < 0 ? { reversed.append(0); return shell.reversed }() : shell
        var oriented: [GeoRing] = []
        for (i, hole) in holes.enumerated() {
            if hole.planarSignedArea > 0 {
                reversed.append(i + 1)
                oriented.append(hole.reversed)
            } else {
                oriented.append(hole)
            }
        }
        return (try GeoPolygon(shell: s, holes: oriented, limits: limits), reversed)
    }
}

/// An areal extent on the Earth reference surface: empty, the whole Earth, or
/// a finite union of polygons.
///
/// A place carries no names, codes, colour, projection or implied radius.
/// It deliberately does not conform to `Equatable`: structural equality of
/// representations is not equality of regions (SC01, no general Place equality).
public struct Place: Sendable {
    /// Whether the place is empty, the whole Earth, or made of polygons.
    public enum Kind: Sendable, Equatable {
        case empty, earth, polygons
    }

    public let kind: Kind
    /// The polygons of a `.polygons` place; empty otherwise.
    public let polygons: [GeoPolygon]

    public static let empty = Place(kind: .empty, polygons: [])
    public static let earth = Place(kind: .earth, polygons: [])

    /// A place made of at least one polygon, all with the same edge model.
    public init(polygons: [GeoPolygon], limits: GeometryLimits = .standard) throws(GeoError) {
        guard let first = polygons.first else { throw .emptyParts }
        guard polygons.count <= limits.partsPerGeometry else {
            throw .limitExceeded(.partsPerGeometry, limit: limits.partsPerGeometry)
        }
        for p in polygons where p.edges != first.edges { throw .mixedEdgeInterpolation }
        var total = 0
        for p in polygons {
            for r in p.rings { total += r.vertices.count }
        }
        guard total <= limits.totalVertices else { throw .limitExceeded(.totalVertices, limit: limits.totalVertices) }
        self.kind = .polygons
        self.polygons = polygons
    }

    /// A place made of one polygon.
    public init(_ polygon: GeoPolygon) {
        self.kind = .polygons
        self.polygons = [polygon]
    }

    private init(kind: Kind, polygons: [GeoPolygon]) {
        self.kind = kind
        self.polygons = polygons
    }

    /// The edge model of a polygon place; `nil` for empty or whole Earth.
    public var edges: EdgeInterpolation? { polygons.first?.edges }

    /// Representation identity (same kind, same rings in the same order). Not region equality.
    public func isStructurallyIdentical(to other: Place) -> Bool {
        kind == other.kind && polygons == other.polygons
    }
}

/// Any supported geometry. Point, path and area stay distinct kinds.
public indirect enum GeoGeometry: Sendable {
    case point(GeoPoint)
    case multiPoint([GeoPoint])
    case path(GeoPath)
    case multiPath([GeoPath])
    case place(Place)
    case collection([GeoGeometry])

    /// Number of positions, including ring closures.
    public var vertexCount: Int {
        switch self {
        case .point: 1
        case .multiPoint(let points): points.count
        case .path(let path): path.vertices.count
        case .multiPath(let paths): paths.reduce(0) { $0 + $1.vertices.count }
        case .place(let place): place.polygons.reduce(0) { $0 + $1.rings.reduce(0) { $0 + $1.vertices.count } }
        case .collection(let members): members.reduce(0) { $0 + $1.vertexCount }
        }
    }

    /// Nesting depth (1 for a non-collection).
    public var depth: Int {
        if case .collection(let members) = self { return 1 + (members.map(\.depth).max() ?? 0) }
        return 1
    }

    /// Checks the whole-geometry bounds (total vertices, nesting) of a finite profile.
    public func validate(limits: GeometryLimits = .standard) throws(GeoError) {
        guard depth <= limits.nestingDepth else { throw .limitExceeded(.nestingDepth, limit: limits.nestingDepth) }
        guard vertexCount <= limits.totalVertices else {
            throw .limitExceeded(.totalVertices, limit: limits.totalVertices)
        }
    }
}

// MARK: - Shared validation

func validateChain(_ vertices: [GeoCoordinate], edges: EdgeInterpolation, minimum: Int,
                   limits: GeometryLimits) throws(GeoError) {
    guard vertices.count >= minimum else { throw .tooFewVertices(required: minimum, found: vertices.count) }
    guard vertices.count <= limits.verticesPerPart else {
        throw .limitExceeded(.verticesPerPart, limit: limits.verticesPerPart)
    }
    for i in 1..<vertices.count {
        let a = vertices[i - 1], b = vertices[i]
        switch edges {
        case .coordinateLinear:
            // In the longitude/latitude plane (180, 0) and (-180, 0) are different
            // positions joined by a real edge, and so are two pole positions.
            if a == b { throw .duplicateVertex(index: i) }
        case .greatCircle:
            if a.isSamePoint(as: b) { throw .duplicateVertex(index: i) }
            if a.isAntipodal(to: b) { throw .antipodalEdge(index: i) }
        }
    }
}
