// SPDX-License-Identifier: Apache-2.0

/// A longitude/latitude bounding box that may cross the antimeridian.
///
/// `west > east` means the box crosses ±180° (for example Fiji: west 177,
/// east -178). A full-longitude box is `west == -180, east == 180`.
public enum GeoBounds: Sendable, Equatable, CustomStringConvertible {
    case empty
    case region(west: Double, east: Double, south: Double, north: Double)

    public var isEmpty: Bool { self == .empty }

    public var crossesAntimeridian: Bool {
        if case .region(let w, let e, _, _) = self { return w > e }
        return false
    }

    public var isFullLongitude: Bool {
        if case .region(let w, let e, _, _) = self { return w == -180 && e == 180 }
        return false
    }

    /// Longitude span in degrees (0 for empty).
    public var longitudeSpan: Double {
        guard case .region(let w, let e, _, _) = self else { return 0 }
        return w <= e ? e - w : e - w + 360
    }

    public var description: String {
        switch self {
        case .empty: "empty"
        case .region(let w, let e, let s, let n): "[west \(w), east \(e), south \(s), north \(n)]"
        }
    }
}

extension GeoGeometry {
    /// The box of all positions in the longitude/latitude plane, never
    /// crossing the antimeridian (RFC 7946 bbox of the stored coordinates).
    /// Exact for coordinate-linear geometry; for great-circle edges it covers
    /// the vertices only.
    public var planarBounds: GeoBounds {
        var acc = PlanarAccumulator()
        acc.add(self)
        return acc.bounds
    }

    /// The smallest box covering the geometry on the sphere under each part's
    /// own edge model: coordinate-linear parts cover their stored longitude
    /// range, great-circle edges their minor arc (including latitude bulges and
    /// enclosed poles), and the box may cross the antimeridian.
    public var sphericalBounds: GeoBounds {
        var acc = SphericalAccumulator()
        acc.add(self)
        return acc.bounds
    }
}

// MARK: - Planar

private struct PlanarAccumulator {
    var west = Double.infinity, east = -Double.infinity
    var south = Double.infinity, north = -Double.infinity

    mutating func add(_ c: GeoCoordinate) {
        west = min(west, c.longitude.degrees); east = max(east, c.longitude.degrees)
        south = min(south, c.latitude.degrees); north = max(north, c.latitude.degrees)
    }

    mutating func add(_ g: GeoGeometry) {
        switch g {
        case .point(let p): add(p.coordinate)
        case .multiPoint(let ps): ps.forEach { add($0.coordinate) }
        case .path(let p): p.vertices.forEach { add($0) }
        case .multiPath(let ps): ps.forEach { $0.vertices.forEach { add($0) } }
        case .place(let place):
            if place.kind == .earth {
                west = -180; east = 180; south = -90; north = 90
            }
            for polygon in place.polygons { polygon.shell.vertices.forEach { add($0) } }
        case .collection(let members): members.forEach { add($0) }
        }
    }

    var bounds: GeoBounds {
        west.isFinite ? .region(west: west, east: east, south: south, north: north) : .empty
    }
}

// MARK: - Spherical

private struct SphericalAccumulator {
    /// Longitude arcs as (start in [-180, 180), length in [0, 360]).
    var arcs: [(start: Double, length: Double)] = []
    var full = false
    var south = Double.infinity, north = -Double.infinity

    mutating func latitude(_ lat: Double) {
        south = min(south, lat); north = max(north, lat)
    }

    mutating func arc(start: Double, length: Double) {
        if length >= 360 { full = true; return }
        arcs.append((Longitude.wrap(start), length))
    }

    mutating func point(_ c: GeoCoordinate) {
        latitude(c.latitude.degrees)
        if !c.isPole { arc(start: c.longitude.degrees, length: 0) }
    }

    mutating func linearChain(_ vs: [GeoCoordinate]) {
        var lo = Double.infinity, hi = -Double.infinity
        for v in vs {
            lo = min(lo, v.longitude.degrees); hi = max(hi, v.longitude.degrees)
            latitude(v.latitude.degrees)
        }
        arc(start: lo, length: hi - lo)
    }

    mutating func greatCircleChain(_ vs: [GeoCoordinate]) {
        for v in vs { point(v) }
        for i in 1..<vs.count {
            let a = vs[i - 1], b = vs[i]
            let (lo, hi) = Spherical.arcLatitudeRange(a, b)
            latitude(lo); latitude(hi)
            if a.isPole || b.isPole { continue }
            let d = Spherical.signedDelta(a.longitude.degrees, b.longitude.degrees)
            if abs(d) == 180 { continue }           // meridian arc over a pole: endpoints only
            arc(start: d >= 0 ? a.longitude.degrees : b.longitude.degrees, length: abs(d))
        }
    }

    mutating func add(_ g: GeoGeometry) {
        switch g {
        case .point(let p): point(p.coordinate)
        case .multiPoint(let ps): ps.forEach { point($0.coordinate) }
        case .path(let p): chain(p.vertices, p.edges)
        case .multiPath(let ps): ps.forEach { chain($0.vertices, $0.edges) }
        case .place(let place):
            if place.kind == .earth { full = true; latitude(-90); latitude(90) }
            for polygon in place.polygons {
                for ring in polygon.rings { chain(ring.vertices, ring.edges) }
                if polygon.edges == .greatCircle {
                    let (northPole, southPole) = Self.poles(polygon)
                    if northPole { full = true; latitude(90) }
                    if southPole { full = true; latitude(-90) }
                }
            }
        case .collection(let members): members.forEach { add($0) }
        }
    }

    mutating func chain(_ vs: [GeoCoordinate], _ edges: EdgeInterpolation) {
        switch edges {
        case .coordinateLinear: linearChain(vs)
        case .greatCircle: greatCircleChain(vs)
        }
    }

    /// Whether the interior (left of every ring) contains the north / south pole.
    static func poles(_ polygon: GeoPolygon) -> (Bool, Bool) {
        var north = true, south = true
        for ring in polygon.rings {
            let (n, s) = ringPoles(ring.vertices)
            north = north && n
            south = south && s
        }
        return (north, south)
    }

    static func ringPoles(_ vs: [GeoCoordinate]) -> (Bool, Bool) {
        let winding = Spherical.longitudeWinding(vs)
        if winding > 180 { return (true, false) }      // eastward around the axis: north on the left
        if winding < -180 { return (false, true) }
        // Winding 0: both poles lie on the same side of the ring.
        let containsBoth = !leftExcludesSouthPole(vs)
        return (containsBoth, containsBoth)
    }

    /// For a ring that does not wind around the axis, the triangle sum is the
    /// signed area of the side without the south pole.
    static func leftExcludesSouthPole(_ vs: [GeoCoordinate]) -> Bool {
        var sum = 0.0
        for i in 1..<vs.count { sum += Spherical.edgeTerm(vs[i - 1], vs[i]) }
        return -2 * sum > 0
    }

    var bounds: GeoBounds {
        guard south.isFinite else { return .empty }
        if full || arcs.isEmpty {
            return .region(west: -180, east: 180, south: south, north: north)
        }
        let sorted = arcs.sorted { $0.start < $1.start }
        var merged: [(start: Double, end: Double)] = []
        for a in sorted {
            if let last = merged.last, a.start <= last.end {
                merged[merged.count - 1].end = max(last.end, a.start + a.length)
            } else {
                merged.append((a.start, a.start + a.length))
            }
        }
        // Circular merge: an arc running past +180 may reach the first ones.
        while merged.count > 1, merged[merged.count - 1].end - 360 >= merged[0].start {
            let last = merged.removeLast()
            merged[0] = (last.start, max(merged[0].end + 360, last.end))
            merged.sort { $0.start < $1.start }
        }
        if merged.contains(where: { $0.end - $0.start >= 360 }) {
            return .region(west: -180, east: 180, south: south, north: north)
        }
        // The box starts after the largest uncovered gap.
        var bestGap = merged[0].start + 360 - merged[merged.count - 1].end
        var startIndex = 0
        for i in 1..<merged.count {
            let gap = merged[i].start - merged[i - 1].end
            if gap > bestGap { bestGap = gap; startIndex = i }
        }
        let endIndex = (startIndex + merged.count - 1) % merged.count
        let west = Longitude.wrap(merged[startIndex].start)
        var east = Longitude.wrap(merged[endIndex].end)
        if east == -180 && merged[endIndex].end != -180 { east = 180 }   // an arc ending on +180
        if bestGap <= 0 {
            return .region(west: -180, east: 180, south: south, north: north)
        }
        return .region(west: west, east: east, south: south, north: north)
    }
}
