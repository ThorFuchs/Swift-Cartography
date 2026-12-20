// SPDX-License-Identifier: Apache-2.0
//
// Planar viewport clipping (d3-geo clip/rectangle and clip/line),
// reimplemented in Swift. See THIRD_PARTY_NOTICES.md.
import Foundation

/// An axis-aligned output rectangle in output units.
public struct PlanarRect: Sendable, Equatable {
    public var x0: Double, y0: Double, x1: Double, y1: Double

    /// A rectangle from two corners.
    public init(x0: Double, y0: Double, x1: Double, y1: Double) {
        self.x0 = x0; self.y0 = y0; self.x1 = x1; self.y1 = y1
    }

    /// The rectangle from the origin to `width` × `height`.
    public init(width: Double, height: Double) { self.init(x0: 0, y0: 0, x1: width, y1: height) }

    public var width: Double { x1 - x0 }
    public var height: Double { y1 - y0 }
}

private let clipMax = 1e9, clipMin = -1e9

/// Liang–Barsky segment clip; updates a and b in place.
private func clipSegment(_ a: inout (Double, Double), _ b: inout (Double, Double), _ r: PlanarRect) -> Bool {
    let ax = a.0, ay = a.1
    let dx = b.0 - ax, dy = b.1 - ay
    var t0 = 0.0, t1 = 1.0
    func edge(_ q: Double, _ d: Double, lower: Bool) -> Bool {
        // lower: the boundary is a minimum (x0 or y0); otherwise a maximum.
        if d == 0 { return lower ? !(q > 0) : !(q < 0) }
        let t = q / d
        if lower {
            if d < 0 { if t < t0 { return false }; if t < t1 { t1 = t } } else { if t > t1 { return false }; if t > t0 { t0 = t } }
        } else {
            if d < 0 { if t > t1 { return false }; if t > t0 { t0 = t } } else { if t < t0 { return false }; if t < t1 { t1 = t } }
        }
        return true
    }
    guard edge(r.x0 - ax, dx, lower: true), edge(r.x1 - ax, dx, lower: false),
          edge(r.y0 - ay, dy, lower: true), edge(r.y1 - ay, dy, lower: false) else { return false }
    if t0 > 0 { a = (ax + t0 * dx, ay + t0 * dy) }
    if t1 < 1 { b = (ax + t1 * dx, ay + t1 * dy) }
    return true
}

final class RectangleClip: GeoStreamSink {
    let r: PlanarRect
    let stream: GeoStreamSink
    var active: GeoStreamSink
    let buffer = ClipBuffer()
    var segments: [[[ClipPoint]]]?
    var polygon: [[(Double, Double)]]?
    var inLine = false
    var first = true
    var x__ = 0.0, y__ = 0.0, v__ = false
    var x_ = Double.nan, y_ = Double.nan, v_ = false
    var isClean = true

    init(_ rect: PlanarRect, _ stream: GeoStreamSink) {
        r = rect
        self.stream = stream
        active = stream
    }

    func visible(_ x: Double, _ y: Double) -> Bool { r.x0 <= x && x <= r.x1 && r.y0 <= y && y <= r.y1 }

    func point(_ x: Double, _ y: Double, _ mark: Int) {
        if inLine { linePoint(x, y) } else if visible(x, y) { active.point(x, y, 0) }
    }

    func polygonStart() {
        active = buffer
        segments = []
        polygon = []
        isClean = true
    }

    func polygonEnd() {
        let startInside = polygonInside()
        let cleanInside = isClean && startInside
        let merged = (segments ?? []).flatMap { $0 }
        if cleanInside || !merged.isEmpty {
            stream.polygonStart()
            if cleanInside {
                stream.lineStart()
                interpolate(nil, nil, 1, stream)
                stream.lineEnd()
            }
            if !merged.isEmpty {
                clipRejoin(merged, compare: { [self] a, b in comparePoint(a.x, b.x) }, startInside: startInside,
                           interpolate: { [self] f, t, d, s in interpolate(f, t, d, s) }, sink: stream)
            }
            stream.polygonEnd()
        }
        active = stream
        segments = nil
        polygon = nil
    }

    func lineStart() {
        inLine = true
        if polygon != nil { polygon!.append([]) }
        first = true
        v_ = false
        x_ = .nan; y_ = .nan
    }

    func lineEnd() {
        if segments != nil {
            linePoint(x__, y__)
            if v__ && v_ { buffer.rejoin() }
            segments!.append(buffer.result())
        }
        inLine = false
        if v_ { active.lineEnd() }
    }

    func sphere() {}

    private func linePoint(_ px: Double, _ py: Double) {
        var x = px, y = py
        let v = visible(x, y)
        if polygon != nil { polygon![polygon!.count - 1].append((x, y)) }
        if first {
            x__ = x; y__ = y; v__ = v
            first = false
            if v {
                active.lineStart()
                active.point(x, y, 0)
            }
        } else if v && v_ {
            active.point(x, y, 0)
        } else {
            x_ = max(clipMin, min(clipMax, x_)); y_ = max(clipMin, min(clipMax, y_))
            x = max(clipMin, min(clipMax, x)); y = max(clipMin, min(clipMax, y))
            var a = (x_, y_), b = (x, y)
            if clipSegment(&a, &b, r) {
                if !v_ {
                    active.lineStart()
                    active.point(a.0, a.1, 0)
                }
                active.point(b.0, b.1, 0)
                if !v { active.lineEnd() }
                isClean = false
            } else if v {
                active.lineStart()
                active.point(x, y, 0)
                isClean = false
            }
        }
        x_ = x; y_ = y; v_ = v
    }

    private func polygonInside() -> Bool {
        var winding = 0
        for ring in polygon ?? [] where ring.count > 1 {
            var b0 = ring[0].0, b1 = ring[0].1
            for j in 1..<ring.count {
                let a0 = b0, a1 = b1
                b0 = ring[j].0; b1 = ring[j].1
                if a1 <= r.y1 {
                    if b1 > r.y1 && (b0 - a0) * (r.y1 - a1) > (b1 - a1) * (r.x0 - a0) { winding += 1 }
                } else if b1 <= r.y1 && (b0 - a0) * (r.y1 - a1) < (b1 - a1) * (r.x0 - a0) {
                    winding -= 1
                }
            }
        }
        return winding != 0
    }

    private func corner(_ p: ClipPoint, _ direction: Int) -> Int {
        if abs(p.x - r.x0) < GeoMath.epsilon { return direction > 0 ? 0 : 3 }
        if abs(p.x - r.x1) < GeoMath.epsilon { return direction > 0 ? 2 : 1 }
        if abs(p.y - r.y0) < GeoMath.epsilon { return direction > 0 ? 1 : 0 }
        return direction > 0 ? 3 : 2
    }

    private func comparePoint(_ a: ClipPoint, _ b: ClipPoint) -> Double {
        let ca = corner(a, 1), cb = corner(b, 1)
        if ca != cb { return Double(ca - cb) }
        switch ca {
        case 0: return b.y - a.y
        case 1: return a.x - b.x
        case 2: return a.y - b.y
        default: return b.x - a.x
        }
    }

    private func interpolate(_ from: ClipPoint?, _ to: ClipPoint?, _ direction: Int, _ stream: GeoStreamSink) {
        var a = 0, a1 = 0
        var walk = true
        if let from, let to {
            a = corner(from, direction)
            a1 = corner(to, direction)
            walk = a != a1 || ((comparePoint(from, to) < 0) != (direction > 0))
        }
        if walk {
            repeat {
                stream.point(a == 0 || a == 3 ? r.x0 : r.x1, a > 1 ? r.y1 : r.y0, 0)
                a = (a + direction + 4) % 4
            } while a != a1
        } else if let to {
            stream.point(to.x, to.y, 0)
        }
    }
}
