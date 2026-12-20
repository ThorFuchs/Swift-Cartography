// SPDX-License-Identifier: Apache-2.0
import CartographyProjection
import Foundation

/// V06: the same MapSpec resolved against two catalogs (Standard 50m and
/// Detail 10m) at the same frame and projection, measured in output units.
///
/// The comparison never claims geographic accuracy from vertex counts. It
/// reports what survives to the page: visible area parts, projected
/// deviation of the coarser outline from the finer one, and cost.
public struct DetailComparison: Sendable {
    /// One side of the comparison.
    public struct Side: Sendable, Equatable {
        public let catalogID: String?
        /// Drawn items per layer id.
        public let items: [String: Int]
        /// Projected vertices in fills, outlines and lines.
        public let vertices: Int
        /// Polygons (area parts) whose projected area is at least `minimumArea` square units.
        public let visibleParts: Int
        public let svgBytes: Int
        /// SVG bytes with Douglas–Peucker level of detail at `simplification` output units.
        public let simplifiedSVGBytes: Int
        public let labels: Int
        /// Resolve plus SVG time in seconds (wall clock, one run).
        public let seconds: Double
    }

    public let frame: MapFrame
    public let standard: Side
    public let detail: Side
    /// Distance in output units from every Detail outline vertex to the nearest Standard outline segment.
    public let deviationMedian: Double
    public let deviationP95: Double
    public let deviationMax: Double
    /// Share of Detail outline vertices further than `tolerance` from the Standard outline.
    public let beyondTolerance: Double
    public let tolerance: Double
    public let minimumArea: Double

    /// Resolves `spec` with both resolvers and measures the drawn scenes.
    /// `outlineLayers` names the stroked layers whose outlines are compared (e.g. coastlines).
    public static func compare(_ spec: MapSpec, standard: MapResolver, detail: MapResolver, outlineLayers: Set<String>,
                               tolerance: Double = 0.5, minimumArea: Double = 0.25, simplification: Double = 0.25) throws(MapError) -> DetailComparison {
        func side(_ resolver: MapResolver) throws(MapError) -> (Side, [[PlanarPoint]]) {
            let start = Date()
            let map = try resolver.resolve(spec)
            let svg = SVGRenderer().render(map)
            let seconds = Date().timeIntervalSince(start)
            var items: [String: Int] = [:], vertices = 0, visible = 0
            var outlines: [[PlanarPoint]] = []
            for item in map.scene.items {
                items[item.layer, default: 0] += 1
                vertices += item.area.polygons.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
                vertices += item.outline.lines.reduce(0) { $0 + $1.count } + item.outline.polygons.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }
                if !item.layer.hasPrefix("decoration:") {
                    visible += item.area.polygons.filter { abs(signedArea($0.first ?? [])) >= minimumArea }.count
                }
                // Outline lines only: clipped fill rings share their frame and seam edges on both sides.
                if outlineLayers.contains(item.layer) { outlines += item.outline.lines }
            }
            let simplified = SVGRenderer(simplification: simplification).render(map).utf8.count
            return (Side(catalogID: map.catalogID, items: items, vertices: vertices, visibleParts: visible,
                         svgBytes: svg.utf8.count, simplifiedSVGBytes: simplified, labels: map.scene.labels.count, seconds: seconds), outlines)
        }
        let (s, coarse) = try side(standard)
        let (d, fine) = try side(detail)
        let distances = SegmentIndex(coarse, cell: 8).distances(from: fine).sorted()
        func q(_ p: Double) -> Double { distances.isEmpty ? 0 : distances[min(distances.count - 1, Int(p * Double(distances.count)))] }
        let beyond = distances.isEmpty ? 0 : Double(distances.filter { $0 > tolerance }.count) / Double(distances.count)
        return DetailComparison(frame: spec.frame, standard: s, detail: d, deviationMedian: q(0.5), deviationP95: q(0.95),
                                deviationMax: distances.last ?? 0, beyondTolerance: beyond, tolerance: tolerance, minimumArea: minimumArea)
    }

    static func signedArea(_ ring: [PlanarPoint]) -> Double {
        guard ring.count >= 3 else { return 0 }
        var a = 0.0
        for i in 0..<ring.count {
            let p = ring[i], q = ring[(i + 1) % ring.count]
            a += p.x * q.y - q.x * p.y
        }
        return a / 2
    }
}

/// Uniform grid of segments for nearest-segment distances.
struct SegmentIndex {
    let cell: Double
    var segments: [(PlanarPoint, PlanarPoint)] = []
    var cells: [Int64: [Int]] = [:]

    init(_ chains: [[PlanarPoint]], cell: Double) {
        self.cell = cell
        for chain in chains where chain.count >= 2 {
            for i in 1..<chain.count { add(chain[i - 1], chain[i]) }
        }
    }

    private func key(_ x: Int64, _ y: Int64) -> Int64 { (x << 32) ^ (y & 0xFFFF_FFFF) }

    private mutating func add(_ a: PlanarPoint, _ b: PlanarPoint) {
        segments.append((a, b))
        let i = segments.count - 1
        let x0 = Int64(floor(min(a.x, b.x) / cell)), x1 = Int64(floor(max(a.x, b.x) / cell))
        let y0 = Int64(floor(min(a.y, b.y) / cell)), y1 = Int64(floor(max(a.y, b.y) / cell))
        for x in x0...x1 { for y in y0...y1 { cells[key(x, y), default: []].append(i) } }
    }

    /// Distance from each point to the nearest segment, searching rings of cells outwards.
    func distances(from chains: [[PlanarPoint]]) -> [Double] {
        guard !segments.isEmpty else { return [] }
        var out: [Double] = []
        for chain in chains {
            for p in chain {
                let cx = Int64(floor(p.x / cell)), cy = Int64(floor(p.y / cell))
                var best = Double.infinity
                var r: Int64 = 0
                while r <= 64 {
                    for x in (cx - r)...(cx + r) {
                        for y in (cy - r)...(cy + r) where max(abs(x - cx), abs(y - cy)) == r {
                            for i in cells[key(x, y)] ?? [] { best = min(best, Self.distance(p, segments[i])) }
                        }
                    }
                    // Any segment outside the searched square is at least r * cell away.
                    if best <= Double(r) * cell { break }
                    r += 1
                }
                if best.isFinite { out.append(best) }
            }
        }
        return out
    }

    static func distance(_ p: PlanarPoint, _ s: (PlanarPoint, PlanarPoint)) -> Double {
        let (a, b) = s
        let dx = b.x - a.x, dy = b.y - a.y
        let len = dx * dx + dy * dy
        var t = len > 0 ? ((p.x - a.x) * dx + (p.y - a.y) * dy) / len : 0
        t = max(0, min(1, t))
        let x = a.x + t * dx - p.x, y = a.y + t * dy - p.y
        return (x * x + y * y).squareRoot()
    }
}
