// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import Foundation

/// How coordinate-linear edges enter the spherical pipeline, which draws
/// great-circle arcs between consecutive positions.
public enum LinearEdgeHandling: Sendable, Equatable {
    /// Insert positions along the longitude/latitude line so that no edge
    /// spans more than `maximumStep` degrees in either axis. The arcs between
    /// them then deviate from the stored line by about
    /// (step/2)² · sin φ · cos φ / 2 radians (≈ 0.001° at 1° steps, 45°N).
    case densify(maximumStep: Double)
    /// Stream the stored positions only: each edge becomes a great-circle arc.
    /// An explicit reinterpretation, used for D3-Geo comparisons.
    case asGreatCircle
}

/// Geometry ready for a projection stream: a `GeoGeometry` with its
/// coordinate-linear edge handling, or the whole sphere (outline).
public struct ProjectableGeometry: Sendable {
    enum Content: Sendable {
        case geometry(GeoGeometry)
        case sphere
    }

    let content: Content
    public var linearEdges: LinearEdgeHandling

    /// Geometry to project; coordinate-linear edges are handled as `linearEdges` says.
    public init(_ geometry: GeoGeometry, linearEdges: LinearEdgeHandling = .densify(maximumStep: 1)) {
        content = .geometry(geometry)
        self.linearEdges = linearEdges
    }

    /// The outline of the whole sphere, clipped like any polygon.
    public static let sphere = ProjectableGeometry(content: .sphere)

    private init(content: Content) {
        self.content = content
        linearEdges = .asGreatCircle
    }

    /// Streams radians into `sink`. Polygon rings are emitted with their
    /// interior on the right (the D3 convention the clip stages expect) and
    /// without their closing position.
    public func stream(into sink: GeoStreamSink) {
        switch content {
        case .sphere: sink.sphere()
        case .geometry(let g): stream(g, sink)
        }
    }

    private func stream(_ g: GeoGeometry, _ sink: GeoStreamSink) {
        switch g {
        case .point(let p): emitPoint(p.coordinate, sink)
        case .multiPoint(let ps): ps.forEach { emitPoint($0.coordinate, sink) }
        case .path(let path): line(path.vertices, path.edges, sink)
        case .multiPath(let paths): paths.forEach { line($0.vertices, $0.edges, sink) }
        case .place(let place):
            switch place.kind {
            case .empty: break
            case .earth: sink.sphere()
            case .polygons:
                for polygon in place.polygons {
                    sink.polygonStart()
                    for ring in polygon.rings {
                        var vs = positions(ring.vertices, ring.edges)
                        vs.reverse()
                        vs.removeLast()       // the closing repeat
                        sink.lineStart()
                        for v in vs { sink.point(v.0, v.1, 0) }
                        sink.lineEnd()
                    }
                    sink.polygonEnd()
                }
            }
        case .collection(let members): members.forEach { stream($0, sink) }
        }
    }

    private func emitPoint(_ c: GeoCoordinate, _ sink: GeoStreamSink) {
        sink.point(c.longitude.degrees * GeoMath.radians, c.latitude.degrees * GeoMath.radians, 0)
    }

    private func line(_ vertices: [GeoCoordinate], _ edges: EdgeInterpolation, _ sink: GeoStreamSink) {
        sink.lineStart()
        for v in positions(vertices, edges) { sink.point(v.0, v.1, 0) }
        sink.lineEnd()
    }

    /// Radians, densified for coordinate-linear edges when asked.
    func positions(_ vertices: [GeoCoordinate], _ edges: EdgeInterpolation) -> [(Double, Double)] {
        let r = GeoMath.radians
        guard edges == .coordinateLinear, case .densify(let step) = linearEdges, step > 0 else {
            return vertices.map { ($0.longitude.degrees * r, $0.latitude.degrees * r) }
        }
        var out: [(Double, Double)] = []
        out.reserveCapacity(vertices.count)
        for i in vertices.indices {
            let b = vertices[i]
            if i > 0 {
                let a = vertices[i - 1]
                let dl = b.longitude.degrees - a.longitude.degrees
                let dp = b.latitude.degrees - a.latitude.degrees
                let samePole = a.isPole && a.latitude == b.latitude
                let n = samePole ? 1 : Int((max(abs(dl), abs(dp)) / step).rounded(.up))
                if n > 1 {
                    for k in 1..<n {
                        let t = Double(k) / Double(n)
                        out.append(((a.longitude.degrees + t * dl) * r, (a.latitude.degrees + t * dp) * r))
                    }
                }
            }
            out.append((b.longitude.degrees * r, b.latitude.degrees * r))
        }
        return out
    }
}

/// Projected output: points, open lines and polygons (each a list of rings,
/// first ring outer, implicitly closed). Output units, y down.
public struct PlanarGeometry: Sendable {
    public var points: [PlanarPoint] = []
    public var lines: [[PlanarPoint]] = []
    public var polygons: [[[PlanarPoint]]] = []

    public var isEmpty: Bool { points.isEmpty && lines.isEmpty && polygons.isEmpty }

    /// Planar geometry from points, lines and polygons.
    public init(points: [PlanarPoint] = [], lines: [[PlanarPoint]] = [], polygons: [[[PlanarPoint]]] = []) {
        self.points = points
        self.lines = lines
        self.polygons = polygons
    }

    /// SVG path data with `digits` fraction digits (rings closed with Z).
    public func svgPathData(digits: Int = 3) -> String {
        func f(_ v: Double) -> String {
            let s = String(format: "%.\(digits)f", v)
            var t = s
            if t.contains(".") {
                while t.hasSuffix("0") { t.removeLast() }
                if t.hasSuffix(".") { t.removeLast() }
            }
            return t == "-0" ? "0" : t
        }
        var out = ""
        func run(_ pts: [PlanarPoint], close: Bool) {
            for (i, p) in pts.enumerated() { out += (i == 0 ? "M" : "L") + f(p.x) + "," + f(p.y) }
            if close && !pts.isEmpty { out += "Z" }
        }
        for line in lines { run(line, close: false) }
        for polygon in polygons { for ring in polygon { run(ring, close: true) } }
        return out
    }
}

final class PlanarCollector: GeoStreamSink {
    var result = PlanarGeometry()
    private var polygon: [[PlanarPoint]]?
    private var current: [PlanarPoint]?

    func point(_ x: Double, _ y: Double, _ mark: Int) {
        if current != nil { current!.append(PlanarPoint(x: x, y: y)) } else { result.points.append(PlanarPoint(x: x, y: y)) }
    }
    func lineStart() { current = [] }
    func lineEnd() {
        guard let line = current else { return }
        current = nil
        if polygon != nil { if !line.isEmpty { polygon!.append(line) } } else if !line.isEmpty { result.lines.append(line) }
    }
    func polygonStart() { polygon = [] }
    func polygonEnd() {
        if let p = polygon, !p.isEmpty { result.polygons.append(p) }
        polygon = nil
    }
    func sphere() {}
}

/// Collects the planar bounding box of everything streamed.
public final class PlanarBoundsSink: GeoStreamSink {
    private var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity

    /// An empty bounds collector.
    public init() {}

    public func point(_ x: Double, _ y: Double, _ mark: Int) {
        if x < x0 { x0 = x }
        if x > x1 { x1 = x }
        if y < y0 { y0 = y }
        if y > y1 { y1 = y }
    }
    public func lineStart() {}
    public func lineEnd() {}
    public func polygonStart() {}
    public func polygonEnd() {}
    public func sphere() {}

    public var rect: PlanarRect? {
        x0.isFinite ? PlanarRect(x0: x0, y0: y0, x1: x1, y1: y1) : nil
    }
}
