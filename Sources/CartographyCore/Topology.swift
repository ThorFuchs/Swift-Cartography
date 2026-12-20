// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A topology defect of an areal geometry (the rules of simple-feature validity,
/// applied to each edge model in its own space).
///
/// Coordinate-linear geometry is checked in the longitude/latitude plane,
/// great-circle geometry on the sphere. The rules:
///
/// - A ring is simple: edges meet only at their shared positions; a ring that
///   touches itself, crosses itself or doubles back along an edge is invalid.
/// - Rings of one polygon and the polygons of one place meet at most at
///   isolated points; crossing or sharing an edge stretch is invalid.
/// - Every hole lies inside its shell, holes do not lie inside one another,
///   and the polygons of a place do not lie inside one another.
///
/// Nothing is repaired: callers decide whether to reject or report.
public struct TopologyIssue: Sendable, Equatable, CustomStringConvertible {
    /// What is wrong. Rings are numbered 0 for the shell, 1… for the holes;
    /// polygons by their position in the place.
    public enum Kind: Sendable, Equatable {
        /// A ring touches or crosses itself, or doubles back along an edge.
        case selfIntersection(polygon: Int, ring: Int)
        /// Two rings of one polygon cross or share an edge stretch.
        case ringsCross(polygon: Int, ring: Int, otherRing: Int)
        /// A hole lies (partly) outside its shell.
        case holeOutsideShell(polygon: Int, hole: Int)
        /// A hole lies inside another hole of the same polygon.
        case holesNested(polygon: Int, hole: Int, otherHole: Int)
        /// Two polygons of a place cross, share an edge stretch, or one lies inside the other.
        case polygonsOverlap(polygon: Int, otherPolygon: Int)
    }

    /// What is wrong, and which rings or polygons are concerned.
    public let kind: Kind
    /// Where the defect was found (an intersection or a position of the offending ring).
    public let location: GeoCoordinate

    /// An issue of `kind` at `location`.
    public init(kind: Kind, location: GeoCoordinate) {
        self.kind = kind
        self.location = location
    }

    /// One line naming the defect, its rings or polygons and its location.
    public var description: String {
        let at = "near \(location)"
        switch kind {
        case .selfIntersection(let p, let r): return "polygon \(p) ring \(r) intersects itself \(at)"
        case .ringsCross(let p, let r, let o): return "polygon \(p): rings \(r) and \(o) cross \(at)"
        case .holeOutsideShell(let p, let h): return "polygon \(p): hole \(h) is not inside the shell \(at)"
        case .holesNested(let p, let h, let o): return "polygon \(p): hole \(h) lies inside hole \(o) \(at)"
        case .polygonsOverlap(let p, let o): return "polygons \(p) and \(o) overlap \(at)"
        }
    }
}

extension GeoPolygon {
    /// Topology defects of this polygon, at most `limit` of them (0 for all).
    public func topologyIssues(limit: Int = 0) -> [TopologyIssue] {
        TopologyChecker(polygons: [self], limit: limit).run()
    }

    /// Throws ``GeoError/invalidTopology(_:)`` for the first topology defect.
    public func validateTopology() throws(GeoError) {
        if let issue = topologyIssues(limit: 1).first { throw .invalidTopology(issue) }
    }
}

extension Place {
    /// Topology defects of the place's polygons, alone and together, at most `limit` (0 for all).
    /// The empty place and the whole Earth have none.
    public func topologyIssues(limit: Int = 0) -> [TopologyIssue] {
        guard kind == .polygons else { return [] }
        return TopologyChecker(polygons: polygons, limit: limit).run()
    }

    /// Throws ``GeoError/invalidTopology(_:)`` for the first topology defect.
    public func validateTopology() throws(GeoError) {
        if let issue = topologyIssues(limit: 1).first { throw .invalidTopology(issue) }
    }
}

extension GeoGeometry {
    /// Topology defects of every place in the geometry (points and paths have
    /// none), at most `limit` (0 for all). Polygon numbers count within each place.
    public func topologyIssues(limit: Int = 0) -> [TopologyIssue] {
        switch self {
        case .point, .multiPoint, .path, .multiPath: return []
        case .place(let place): return place.topologyIssues(limit: limit)
        case .collection(let members):
            var out: [TopologyIssue] = []
            for m in members {
                out += m.topologyIssues(limit: limit == 0 ? 0 : limit - out.count)
                if limit > 0 && out.count >= limit { break }
            }
            return out
        }
    }

    /// Throws ``GeoError/invalidTopology(_:)`` for the first topology defect.
    public func validateTopology() throws(GeoError) {
        if let issue = topologyIssues(limit: 1).first { throw .invalidTopology(issue) }
    }
}

// MARK: - Checker

/// How two edges meet.
enum EdgeContact {
    case none
    /// They meet at one point that is an endpoint of at least one of them.
    case touch(Vector3OrPlanar)
    /// They cross at an interior point of both.
    case cross(Vector3OrPlanar)
    /// They share a stretch of positive length.
    case overlap(Vector3OrPlanar)
}

/// A contact location in the edge model's own space.
enum Vector3OrPlanar {
    case planar(Double, Double)
    case sphere(Vector3)

    var coordinate: GeoCoordinate {
        switch self {
        case .planar(let x, let y):
            return GeoCoordinate.clamped(longitude: x, latitude: y)
        case .sphere(let v):
            let n = v.length
            let lat = asin(max(-1, min(1, v.z / n))) * 180 / .pi
            let lon = atan2(v.y, v.x) * 180 / .pi
            return GeoCoordinate.clamped(longitude: lon, latitude: lat)
        }
    }
}

struct TopologyChecker {
    struct Edge {
        let polygon: Int
        let ring: Int
        let index: Int
        let lo: Double
        let hi: Double
        let yLo: Double
        let yHi: Double
    }

    let polygons: [GeoPolygon]
    let limit: Int
    let spherical: Bool
    /// rings[p][r] = positions in the model's space.
    let planar: [[[(Double, Double)]]]
    let vectors: [[[Vector3]]]

    init(polygons: [GeoPolygon], limit: Int) {
        self.polygons = polygons
        self.limit = limit
        spherical = polygons.first?.edges == .greatCircle
        planar = spherical ? [] : polygons.map { $0.rings.map { $0.vertices.map { ($0.longitude.degrees, $0.latitude.degrees) } } }
        vectors = spherical ? polygons.map { $0.rings.map { $0.vertices.map(\.unitVector) } } : []
    }

    func ringCount(_ p: Int) -> Int { polygons[p].holes.count + 1 }
    func vertexCount(_ p: Int, _ r: Int) -> Int { spherical ? vectors[p][r].count : planar[p][r].count }

    func run() -> [TopologyIssue] {
        var issues: [TopologyIssue] = []
        var crossed = Set<[Int]>()
        func full() -> Bool { limit > 0 && issues.count >= limit }

        // 1. Edge contacts, found with a sweep over each edge's coordinate range.
        var edges: [Edge] = []
        for p in polygons.indices {
            for r in 0..<ringCount(p) {
                let n = vertexCount(p, r)
                for i in 0..<(n - 1) { edges.append(edge(p, r, i)) }
            }
        }
        edges.sort { $0.lo < $1.lo }
        var active: [Edge] = []
        var reported = Set<[Int]>()
        sweep: for e in edges {
            active.removeAll { $0.hi < e.lo }
            for a in active where a.yHi >= e.yLo && a.yLo <= e.yHi {
                guard let issue = classify(a, e) else { continue }
                let key = issueKey(issue.kind)
                if case .selfIntersection = issue.kind {} else { crossed.insert(key) }
                if reported.insert(key).inserted {
                    issues.append(issue)
                    if full() { break sweep }
                }
            }
            active.append(e)
        }
        if full() { return issues }

        // 2. Containment, for rings that do not cross.
        for p in polygons.indices {
            let holes = polygons[p].holes.count
            for h in 0..<holes where !crossed.contains([1, p, 0, h + 1]) {
                if let v = representative(p, h + 1, against: (p, 0)), !inside(v, p, 0) {
                    issues.append(TopologyIssue(kind: .holeOutsideShell(polygon: p, hole: h + 1), location: v.coordinate))
                    if full() { return issues }
                }
            }
            for h in 0..<holes {
                for o in 0..<holes where o != h && !crossed.contains([1, p, min(h, o) + 1, max(h, o) + 1]) && mayContain(p, o + 1, p, h + 1) {
                    // Planar: inside the other hole's ring. Sphere: outside its left side (holes run clockwise).
                    if let v = representative(p, h + 1, against: (p, o + 1)), inside(v, p, o + 1) != spherical {
                        issues.append(TopologyIssue(kind: .holesNested(polygon: p, hole: h + 1, otherHole: o + 1), location: v.coordinate))
                        if full() { return issues }
                    }
                }
            }
        }
        for p in polygons.indices {
            for o in polygons.indices where o != p && !crossed.contains([2, min(p, o), max(p, o)]) && mayContain(o, 0, p, 0) {
                guard let v = representative(p, 0, against: (o, 0)), inside(v, o, 0) else { continue }
                let inHole = (0..<polygons[o].holes.count).contains { h in
                    spherical ? !inside(v, o, h + 1) : inside(v, o, h + 1)
                }
                if !inHole && !reported.contains([2, min(p, o), max(p, o)]) {
                    reported.insert([2, min(p, o), max(p, o)])
                    issues.append(TopologyIssue(kind: .polygonsOverlap(polygon: min(p, o), otherPolygon: max(p, o)), location: v.coordinate))
                    if full() { return issues }
                }
            }
        }
        return issues
    }

    func issueKey(_ kind: TopologyIssue.Kind) -> [Int] {
        switch kind {
        case .selfIntersection(let p, let r): [0, p, r]
        case .ringsCross(let p, let r, let o): [1, p, min(r, o), max(r, o)]
        case .polygonsOverlap(let p, let o): [2, min(p, o), max(p, o)]
        case .holeOutsideShell(let p, let h): [3, p, h]
        case .holesNested(let p, let h, let o): [4, p, h, o]
        }
    }

    func edge(_ p: Int, _ r: Int, _ i: Int) -> Edge {
        if spherical {
            let a = polygons[p].rings[r].vertices[i], b = polygons[p].rings[r].vertices[i + 1]
            let (lo, hi) = Spherical.arcLatitudeRange(a, b)
            // Pad by a hair so rounding in the latitude range never hides a contact.
            return Edge(polygon: p, ring: r, index: i, lo: lo - 1e-9, hi: hi + 1e-9, yLo: -.infinity, yHi: .infinity)
        }
        let a = planar[p][r][i], b = planar[p][r][i + 1]
        return Edge(polygon: p, ring: r, index: i, lo: min(a.0, b.0), hi: max(a.0, b.0), yLo: min(a.1, b.1), yHi: max(a.1, b.1))
    }

    /// The issue two edges raise, if any.
    func classify(_ a: Edge, _ b: Edge) -> TopologyIssue? {
        let contact = spherical ? sphereContact(a, b) : planarContact(a, b)
        if a.polygon == b.polygon && a.ring == b.ring {
            let n = vertexCount(a.polygon, a.ring) - 1
            let adjacent = abs(a.index - b.index) == 1 || abs(a.index - b.index) == n - 1
            switch contact {
            case .none: return nil
            case .touch(let at), .cross(let at):
                if adjacent { return nil }
                return TopologyIssue(kind: .selfIntersection(polygon: a.polygon, ring: a.ring), location: at.coordinate)
            case .overlap(let at):
                return TopologyIssue(kind: .selfIntersection(polygon: a.polygon, ring: a.ring), location: at.coordinate)
            }
        }
        switch contact {
        case .none, .touch: return nil
        case .cross(let at), .overlap(let at):
            if a.polygon == b.polygon {
                return TopologyIssue(kind: .ringsCross(polygon: a.polygon, ring: min(a.ring, b.ring), otherRing: max(a.ring, b.ring)),
                                     location: at.coordinate)
            }
            return TopologyIssue(kind: .polygonsOverlap(polygon: min(a.polygon, b.polygon), otherPolygon: max(a.polygon, b.polygon)),
                                 location: at.coordinate)
        }
    }

    // MARK: Planar (coordinate-linear)

    static func orient(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Double {
        (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
    }

    /// Whether c, collinear with a–b, lies within the closed segment.
    static func within(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> Bool {
        min(a.0, b.0) <= c.0 && c.0 <= max(a.0, b.0) && min(a.1, b.1) <= c.1 && c.1 <= max(a.1, b.1)
    }

    func planarContact(_ ea: Edge, _ eb: Edge) -> EdgeContact {
        let p1 = planar[ea.polygon][ea.ring][ea.index], p2 = planar[ea.polygon][ea.ring][ea.index + 1]
        let q1 = planar[eb.polygon][eb.ring][eb.index], q2 = planar[eb.polygon][eb.ring][eb.index + 1]
        let o1 = Self.orient(p1, p2, q1), o2 = Self.orient(p1, p2, q2)
        let o3 = Self.orient(q1, q2, p1), o4 = Self.orient(q1, q2, p2)
        if o1 == 0 && o2 == 0 {
            // Collinear: compare along the dominant axis.
            let useX = abs(p2.0 - p1.0) >= abs(p2.1 - p1.1)
            func t(_ c: (Double, Double)) -> Double { useX ? c.0 : c.1 }
            let lo = max(min(t(p1), t(p2)), min(t(q1), t(q2)))
            let hi = min(max(t(p1), t(p2)), max(t(q1), t(q2)))
            if lo > hi { return .none }
            let at = [p1, p2, q1, q2].first { t($0) == lo } ?? p1
            return lo < hi ? .overlap(.planar(at.0, at.1)) : .touch(.planar(at.0, at.1))
        }
        if (o1 > 0 && o2 < 0 || o1 < 0 && o2 > 0) && (o3 > 0 && o4 < 0 || o3 < 0 && o4 > 0) {
            let s = o3 / (o3 - o4)
            return .cross(.planar(p1.0 + s * (p2.0 - p1.0), p1.1 + s * (p2.1 - p1.1)))
        }
        if o1 == 0 && Self.within(p1, p2, q1) { return .touch(.planar(q1.0, q1.1)) }
        if o2 == 0 && Self.within(p1, p2, q2) { return .touch(.planar(q2.0, q2.1)) }
        if o3 == 0 && Self.within(q1, q2, p1) { return .touch(.planar(p1.0, p1.1)) }
        if o4 == 0 && Self.within(q1, q2, p2) { return .touch(.planar(p2.0, p2.1)) }
        return .none
    }

    // MARK: Spherical (great-circle)

    static let tolerance = 1e-12

    /// Whether unit vector s lies on the minor arc a→b with normal n = a × b.
    static func onArc(_ s: Vector3, _ a: Vector3, _ b: Vector3, _ n: Vector3) -> Bool {
        let scale = n.length
        return a.cross(s).dot(n) >= -tolerance * scale && s.cross(b).dot(n) >= -tolerance * scale
    }

    static func same(_ a: Vector3, _ b: Vector3) -> Bool { a.cross(b).length < tolerance && a.dot(b) > 0 }

    func sphereContact(_ ea: Edge, _ eb: Edge) -> EdgeContact {
        let a1 = vectors[ea.polygon][ea.ring][ea.index], a2 = vectors[ea.polygon][ea.ring][ea.index + 1]
        let b1 = vectors[eb.polygon][eb.ring][eb.index], b2 = vectors[eb.polygon][eb.ring][eb.index + 1]
        let n1 = a1.cross(a2), n2 = b1.cross(b2)
        let d = n1.cross(n2)
        if d.length < Self.tolerance * n1.length * n2.length {
            // Same great circle: overlap when an endpoint lies strictly inside the other arc.
            let interior = [(b1, a1, a2, n1), (b2, a1, a2, n1), (a1, b1, b2, n2), (a2, b1, b2, n2)].first { s, x, y, n in
                Self.onArc(s, x, y, n) && !Self.same(s, x) && !Self.same(s, y)
            }
            if let (s, _, _, _) = interior { return .overlap(.sphere(s)) }
            if Self.same(a1, b1) && Self.same(a2, b2) || Self.same(a1, b2) && Self.same(a2, b1) { return .overlap(.sphere(a1)) }
            for s in [a1, a2] where Self.same(s, b1) || Self.same(s, b2) { return .touch(.sphere(s)) }
            return .none
        }
        let x = d.scaled(1 / d.length)
        for s in [x, x.scaled(-1)] where Self.onArc(s, a1, a2, n1) && Self.onArc(s, b1, b2, n2) {
            let atEnd = [a1, a2, b1, b2].contains { Self.same($0, s) }
            return atEnd ? .touch(.sphere(s)) : .cross(.sphere(s))
        }
        return .none
    }

    // MARK: Containment

    /// A position of ring (p, r) that is not on ring `other`, so that its side
    /// of `other` is decided; nil when every position lies on `other`.
    func representative(_ p: Int, _ r: Int, against other: (Int, Int)) -> Vector3OrPlanar? {
        let n = vertexCount(p, r) - 1
        for i in 0..<n {
            if spherical {
                let v = vectors[p][r][i]
                if !onRing(.sphere(v), other.0, other.1) { return .sphere(v) }
            } else {
                let c = planar[p][r][i]
                if !onRing(.planar(c.0, c.1), other.0, other.1) { return .planar(c.0, c.1) }
            }
        }
        return nil
    }

    func onRing(_ point: Vector3OrPlanar, _ p: Int, _ r: Int) -> Bool {
        let n = vertexCount(p, r) - 1
        switch point {
        case .planar(let x, let y):
            let c = (x, y), ring = planar[p][r]
            for i in 0..<n where Self.orient(ring[i], ring[i + 1], c) == 0 && Self.within(ring[i], ring[i + 1], c) { return true }
            return false
        case .sphere(let v):
            let ring = vectors[p][r]
            for i in 0..<n {
                let normal = ring[i].cross(ring[i + 1])
                if abs(normal.dot(v)) < Self.tolerance * normal.length && Self.onArc(v, ring[i], ring[i + 1], normal) { return true }
            }
            return false
        }
    }

    /// Planar: inside the ring's region (crossing number). Sphere: inside the region to the ring's left.
    func inside(_ point: Vector3OrPlanar, _ p: Int, _ r: Int) -> Bool {
        switch point {
        case .planar(let x, let y):
            let ring = planar[p][r]
            var inside = false
            for i in 0..<(ring.count - 1) {
                let a = ring[i], b = ring[i + 1]
                if (a.1 > y) != (b.1 > y) {
                    let cx = a.0 + (y - a.1) / (b.1 - a.1) * (b.0 - a.0)
                    if x < cx { inside.toggle() }
                }
            }
            return inside
        case .sphere(let v):
            return Spherical.isLeft(of: vectors[p][r], point: v)
        }
    }

    /// Cheap rejection: could ring (p, r) contain ring (q, s)? (Bounding ranges overlap.)
    func mayContain(_ p: Int, _ r: Int, _ q: Int, _ s: Int) -> Bool {
        guard !spherical else { return true }
        let a = planar[p][r], b = planar[q][s]
        let ax = a.map(\.0), ay = a.map(\.1), bx = b.map(\.0), by = b.map(\.1)
        return ax.min()! <= bx.max()! && bx.min()! <= ax.max()! && ay.min()! <= by.max()! && by.min()! <= ay.max()!
    }
}

extension Spherical {
    /// Whether `point` (unit vector) lies in the region to the left of a closed
    /// great-circle ring. This is d3-geo's polygonContains (ISC, see
    /// THIRD_PARTY_NOTICES.md), run on the reversed ring because d3 keeps the
    /// interior on the right.
    static func isLeft(of ring: [Vector3], point: Vector3) -> Bool {
        let epsilon = 1e-6, epsilon2 = 1e-12
        func lonLat(_ v: Vector3) -> (Double, Double) {
            (atan2(v.y, v.x), asin(max(-1, min(1, v.z / v.length))))
        }
        let (lambda, p) = lonLat(point)
        var phi = p
        let sinPhi = sin(phi)
        let normal = Vector3(x: sin(lambda), y: -cos(lambda), z: 0)
        if sinPhi == 1 { phi = .pi / 2 + epsilon } else if sinPhi == -1 { phi = -.pi / 2 - epsilon }
        let points = ring.reversed().map(lonLat)
        let vectors = Array(ring.reversed())
        var angle = 0.0, winding = 0, sum = 0.0, compensation = 0.0
        let m = points.count
        guard m > 0 else { return false }
        var point0 = points[m - 1], vector0 = vectors[m - 1]
        var lambda0 = point0.0
        var phi0 = point0.1 / 2 + .pi / 4
        var sinPhi0 = sin(phi0), cosPhi0 = cos(phi0)
        for j in 0..<m {
            let point1 = points[j], vector1 = vectors[j]
            let lambda1 = point1.0
            let phi1 = point1.1 / 2 + .pi / 4
            let sinPhi1 = sin(phi1), cosPhi1 = cos(phi1)
            let delta = lambda1 - lambda0
            let sign: Double = delta >= 0 ? 1 : -1
            let absDelta = sign * delta
            let antimeridian = absDelta > .pi
            let k = sinPhi0 * sinPhi1
            // Kahan summation of the triangle terms.
            let term = atan2(k * sign * sin(absDelta), cosPhi0 * cosPhi1 + k * cos(absDelta)) - compensation
            let total = sum + term
            compensation = (total - sum) - term
            sum = total
            angle += antimeridian ? delta + sign * 2 * .pi : delta
            if (antimeridian != (lambda0 >= lambda)) != (lambda1 >= lambda) {
                let arcRaw = vector0.cross(vector1)
                let arc = arcRaw.scaled(1 / arcRaw.length)
                let cut = normal.cross(arc)
                let intersection = cut.scaled(1 / cut.length)
                let flip = antimeridian != (delta >= 0)
                let phiArc = (flip ? -1.0 : 1.0) * asin(max(-1, min(1, intersection.z)))
                if phi > phiArc || (phi == phiArc && (arc.x != 0 || arc.y != 0)) {
                    winding += flip ? 1 : -1
                }
            }
            lambda0 = lambda1; sinPhi0 = sinPhi1; cosPhi0 = cosPhi1; point0 = point1; vector0 = vector1
            phi0 = phi1
        }
        let southPoleInside = angle < -epsilon || (angle < epsilon && sum < -epsilon2)
        return southPoleInside != (winding & 1 != 0)
    }
}

extension GeoCoordinate {
    /// A coordinate from computed degrees, clamped into range (for reporting locations only).
    static func clamped(longitude: Double, latitude: Double) -> GeoCoordinate {
        let lon = longitude.isFinite ? min(180, max(-180, longitude)) : 0
        let lat = latitude.isFinite ? min(90, max(-90, latitude)) : 0
        return GeoCoordinate(try! Longitude(degrees: lon), try! Latitude(degrees: lat))
    }
}
