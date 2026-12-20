// SPDX-License-Identifier: Apache-2.0

extension PlanarGeometry {
    /// Douglas–Peucker simplification in output units, for level of detail at a given frame.
    ///
    /// Every kept vertex is an original vertex, and no original vertex lies further
    /// than `tolerance` from the simplified chain it belongs to. Line ends are kept.
    /// Rings keep at least three vertices; a polygon whose outer ring encloses less
    /// than `tolerance²` is dropped, and so is such a hole; a line whose extent is
    /// below `tolerance` in both directions is dropped. Points are unchanged.
    /// The result depends only on the input and the tolerance (deterministic).
    public func simplified(tolerance: Double) -> PlanarGeometry {
        guard tolerance > 0, tolerance.isFinite else { return self }
        let minimumArea = tolerance * tolerance
        var out = PlanarGeometry(points: points)
        out.lines = lines.filter { line in
            guard let first = line.first else { return false }
            var x0 = first.x, x1 = first.x, y0 = first.y, y1 = first.y
            for p in line { x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
            return x1 - x0 >= tolerance || y1 - y0 >= tolerance
        }.map { Self.douglasPeucker($0, tolerance) }
        for polygon in polygons {
            guard let outer = polygon.first, abs(Self.area(outer)) >= minimumArea else { continue }
            var rings: [[PlanarPoint]] = []
            for (i, ring) in polygon.enumerated() {
                if i > 0, abs(Self.area(ring)) < minimumArea { continue }
                let s = Self.simplifyRing(ring, tolerance)
                if s.count >= 3 { rings.append(s) } else if i == 0 { rings.append(ring) }
            }
            out.polygons.append(rings)
        }
        return out
    }

    /// Total vertex count of lines and rings.
    public var vertexCount: Int {
        points.count + lines.reduce(0) { $0 + $1.count } + polygons.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
    }

    static func area(_ ring: [PlanarPoint]) -> Double {
        guard ring.count >= 3 else { return 0 }
        var a = 0.0
        var j = ring.count - 1
        for i in 0..<ring.count {
            a += ring[j].x * ring[i].y - ring[i].x * ring[j].y
            j = i
        }
        return a / 2
    }

    /// A ring is split at its first vertex and the vertex furthest from it, so both halves keep fixed ends.
    static func simplifyRing(_ ring: [PlanarPoint], _ tolerance: Double) -> [PlanarPoint] {
        var pts = ring
        if pts.count > 1, pts.first == pts.last { pts.removeLast() }
        guard pts.count > 3 else { return pts }
        var far = 0, best = -1.0
        for (i, p) in pts.enumerated() {
            let d = (p.x - pts[0].x) * (p.x - pts[0].x) + (p.y - pts[0].y) * (p.y - pts[0].y)
            if d > best { best = d; far = i }
        }
        let a = douglasPeucker(Array(pts[0...far]), tolerance)
        let b = douglasPeucker(Array(pts[far...]) + [pts[0]], tolerance)
        return a + b.dropFirst().dropLast()
    }

    static func douglasPeucker(_ pts: [PlanarPoint], _ tolerance: Double) -> [PlanarPoint] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true
        keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        let t2 = tolerance * tolerance
        while let (s, e) = stack.popLast() {
            guard e > s + 1 else { continue }
            var index = -1, best = -1.0
            for i in (s + 1)..<e {
                let d = segmentDistance2(pts[i], pts[s], pts[e])
                if d > best { best = d; index = i }
            }
            if best > t2 {
                keep[index] = true
                stack.append((s, index))
                stack.append((index, e))
            }
        }
        return pts.indices.filter { keep[$0] }.map { pts[$0] }
    }

    static func segmentDistance2(_ p: PlanarPoint, _ a: PlanarPoint, _ b: PlanarPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = dx * dx + dy * dy
        var t = len > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / len : 0
        t = max(0, min(1, t))
        let x = a.x + t * dx - p.x, y = a.y + t * dy - p.y
        return x * x + y * y
    }
}
