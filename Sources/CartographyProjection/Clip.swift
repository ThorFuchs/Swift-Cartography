// SPDX-License-Identifier: Apache-2.0
//
// Generic spherical polygon clipping (d3-geo clip/index, buffer, rejoin and
// polygonContains), reimplemented in Swift. See THIRD_PARTY_NOTICES.md.
import Foundation

/// A stage that cuts lines into visible pieces and reports whether it cut.
/// `clean()`: 0 = cut (or empty), 1 = not cut, bit 2 = rejoin first and last piece.
protocol ClipLine: GeoStreamSink {
    func clean() -> Int
}

typealias ClipInterpolate = (_ from: ClipPoint?, _ to: ClipPoint?, _ direction: Int, _ sink: GeoStreamSink) -> Void

/// Collects the pieces a clip line produces.
final class ClipBuffer: GeoStreamSink {
    var lines: [[ClipPoint]] = []

    func point(_ x: Double, _ y: Double, _ mark: Int) {
        lines[lines.count - 1].append(ClipPoint(x: x, y: y, m: mark))
    }
    func lineStart() { lines.append([]) }
    func lineEnd() {}
    func polygonStart() {}
    func polygonEnd() {}
    func sphere() {}

    func rejoin() {
        if lines.count > 1 {
            let last = lines.removeLast()
            let first = lines.removeFirst()
            lines.append(last + first)
        }
    }

    func result() -> [[ClipPoint]] {
        let r = lines
        lines = []
        return r
    }
}

/// Spherical clip stage: antimeridian cutting or a small-circle (horizon) clip.
final class SphericalClip: GeoStreamSink {
    let sink: GeoStreamSink
    let visible: (Double, Double) -> Bool
    let interpolate: ClipInterpolate
    let start: (Double, Double)
    let line: ClipLine
    let ringBuffer = ClipBuffer()
    let ringSink: ClipLine

    var inPolygon = false
    var inLine = false
    var polygonStarted = false
    var segments: [[[ClipPoint]]] = []
    var polygon: [[(Double, Double)]] = []
    var ring: [(Double, Double)]?

    init(sink: GeoStreamSink, visible: @escaping (Double, Double) -> Bool,
         makeLine: (GeoStreamSink) -> ClipLine, interpolate: @escaping ClipInterpolate, start: (Double, Double)) {
        self.sink = sink
        self.visible = visible
        self.interpolate = interpolate
        self.start = start
        self.line = makeLine(sink)
        self.ringSink = makeLine(ringBuffer)
    }

    func point(_ lambda: Double, _ phi: Double, _ mark: Int) {
        if inPolygon {
            ring?.append((lambda, phi))
            ringSink.point(lambda, phi, 0)
        } else if inLine {
            line.point(lambda, phi, 0)
        } else if visible(lambda, phi) {
            sink.point(lambda, phi, 0)
        }
    }

    func lineStart() {
        if inPolygon {
            ringSink.lineStart()
            ring = []
        } else {
            inLine = true
            line.lineStart()
        }
    }

    func lineEnd() {
        if inPolygon { ringEnd(); return }
        inLine = false
        line.lineEnd()
    }

    func polygonStart() {
        inPolygon = true
        segments = []
        polygon = []
    }

    func polygonEnd() {
        inPolygon = false
        let merged = segments.flatMap { $0 }
        let startInside = polygonContains(polygon, start)
        if !merged.isEmpty {
            if !polygonStarted { sink.polygonStart(); polygonStarted = true }
            clipRejoin(merged, compare: compareIntersection, startInside: startInside, interpolate: interpolate, sink: sink)
        } else if startInside {
            if !polygonStarted { sink.polygonStart(); polygonStarted = true }
            sink.lineStart()
            interpolate(nil, nil, 1, sink)
            sink.lineEnd()
        }
        if polygonStarted { sink.polygonEnd(); polygonStarted = false }
        segments = []
        polygon = []
    }

    func sphere() {
        sink.polygonStart()
        sink.lineStart()
        interpolate(nil, nil, 1, sink)
        sink.lineEnd()
        sink.polygonEnd()
    }

    private func ringEnd() {
        guard let first = ring?.first else {
            ringSink.lineEnd()
            ring = nil
            return
        }
        // Close the ring for the line clip, then forget the closing point.
        ring?.append(first)
        ringSink.point(first.0, first.1, 0)
        ringSink.lineEnd()
        let clean = ringSink.clean()
        var ringSegments = ringBuffer.result()
        var closed = ring ?? []
        closed.removeLast()
        polygon.append(closed)
        ring = nil

        guard !ringSegments.isEmpty else { return }
        if clean & 1 != 0 {
            let segment = ringSegments[0]
            let m = segment.count - 1
            if m > 0 {
                if !polygonStarted { sink.polygonStart(); polygonStarted = true }
                sink.lineStart()
                for i in 0..<m { sink.point(segment[i].x, segment[i].y, 0) }
                sink.lineEnd()
            }
            return
        }
        if ringSegments.count > 1 && clean & 2 != 0 {
            let last = ringSegments.removeLast()
            let firstSegment = ringSegments.removeFirst()
            ringSegments.append(last + firstSegment)
        }
        segments.append(ringSegments.filter { $0.count > 1 })
    }
}

/// Orders intersections along the clip edge (shared by antimeridian and circle clips).
func compareIntersection(_ a: Intersection, _ b: Intersection) -> Double {
    let ax = a.x, bx = b.x
    let ka = ax.x < 0 ? ax.y - GeoMath.halfPi - GeoMath.epsilon : GeoMath.halfPi - ax.y
    let kb = bx.x < 0 ? bx.y - GeoMath.halfPi - GeoMath.epsilon : GeoMath.halfPi - bx.y
    return ka - kb
}

final class Intersection {
    var x: ClipPoint
    var z: [ClipPoint]?
    var o: Intersection!
    var e: Bool
    var v = false
    var n: Intersection!
    var p: Intersection!

    init(_ point: ClipPoint, _ points: [ClipPoint]?, _ entry: Bool) {
        x = point
        z = points
        e = entry
    }
}

/// Rejoins visible pieces of a polygon by interpolating along the clip edge.
func clipRejoin(_ segments: [[ClipPoint]], compare: (Intersection, Intersection) -> Double, startInside: Bool,
                interpolate: ClipInterpolate, sink: GeoStreamSink) {
    var subject: [Intersection] = []
    var clip: [Intersection] = []
    // Links form cycles; break them when done.
    var all: [Intersection] = []
    defer { for i in all { i.o = nil; i.n = nil; i.p = nil } }

    for original in segments {
        var segment = original
        let n = segment.count - 1
        if n <= 0 { continue }
        var p0 = segment[0], p1 = segment[n]
        if GeoMath.pointEqual(p0, p1) {
            if p0.m == 0 && p1.m == 0 {
                sink.lineStart()
                for i in 0..<n { p0 = segment[i]; sink.point(p0.x, p0.y, 0) }
                sink.lineEnd()
                continue
            }
            // Degenerate case: move the end point.
            segment[n].x += 2 * GeoMath.epsilon
            p1 = segment[n]
        }
        let a = Intersection(p0, segment, true), ao = Intersection(p0, nil, false)
        a.o = ao; ao.o = a
        let b = Intersection(p1, segment, false), bo = Intersection(p1, nil, true)
        b.o = bo; bo.o = b
        subject.append(a); clip.append(ao)
        subject.append(b); clip.append(bo)
        all.append(contentsOf: [a, ao, b, bo])
    }
    guard !subject.isEmpty else { return }

    clip = stableSort(clip, by: compare)
    link(subject)
    link(clip)
    var inside = startInside
    for c in clip {
        inside = !inside
        c.e = inside
    }

    let start = subject[0]
    while true {
        var current = start
        var isSubject = true
        while current.v {
            current = current.n
            if current === start { return }
        }
        var points = current.z
        sink.lineStart()
        repeat {
            current.v = true
            current.o.v = true
            if current.e {
                if isSubject {
                    for pt in points ?? [] { sink.point(pt.x, pt.y, 0) }
                } else {
                    interpolate(current.x, current.n.x, 1, sink)
                }
                current = current.n
            } else {
                if isSubject {
                    points = current.p.z
                    for pt in (points ?? []).reversed() { sink.point(pt.x, pt.y, 0) }
                } else {
                    interpolate(current.x, current.p.x, -1, sink)
                }
                current = current.p
            }
            current = current.o
            points = current.z
            isSubject = !isSubject
        } while !current.v
        sink.lineEnd()
    }
}

/// JavaScript's Array.prototype.sort is stable (ES2019); keep the same order for ties.
func stableSort<T>(_ items: [T], by compare: (T, T) -> Double) -> [T] {
    items.enumerated().sorted { a, b in
        let c = compare(a.element, b.element)
        return c < 0 || (c == 0 && a.offset < b.offset) || (c.isNaN && a.offset < b.offset)
    }.map(\.element)
}

private func link(_ array: [Intersection]) {
    guard let first = array.first else { return }
    var a = first
    for b in array.dropFirst() {
        a.n = b
        b.p = a
        a = b
    }
    a.n = first
    first.p = a
}

private func longitude(_ lambda: Double) -> Double {
    abs(lambda) <= .pi ? lambda : (lambda > 0 ? 1 : -1) * GeoMath.remJS(abs(lambda) + .pi, GeoMath.tau) - .pi * (lambda > 0 ? 1 : -1)
}

/// Whether `point` lies inside a spherical polygon whose interior is to the right of its rings (D3 winding).
func polygonContains(_ polygon: [[(Double, Double)]], _ point: (Double, Double)) -> Bool {
    let lambda = longitude(point.0)
    var phi = point.1
    let sinPhi = sin(phi)
    let normal = (sin(lambda), -cos(lambda), 0.0)
    var angle = 0.0
    var winding = 0
    var sum = CompensatedSum()

    if sinPhi == 1 { phi = GeoMath.halfPi + GeoMath.epsilon } else if sinPhi == -1 { phi = -GeoMath.halfPi - GeoMath.epsilon }

    for ring in polygon {
        let m = ring.count
        if m == 0 { continue }
        var point0 = ring[m - 1]
        var lambda0 = longitude(point0.0)
        let phi0 = point0.1 / 2 + GeoMath.quarterPi
        var sinPhi0 = sin(phi0), cosPhi0 = cos(phi0)
        for j in 0..<m {
            let point1 = ring[j]
            let lambda1 = longitude(point1.0)
            let phi1 = point1.1 / 2 + GeoMath.quarterPi
            let sinPhi1 = sin(phi1), cosPhi1 = cos(phi1)
            let delta = lambda1 - lambda0
            let sign: Double = delta >= 0 ? 1 : -1
            let absDelta = sign * delta
            let antimeridian = absDelta > .pi
            let k = sinPhi0 * sinPhi1

            sum.add(atan2(k * sign * sin(absDelta), cosPhi0 * cosPhi1 + k * cos(absDelta)))
            angle += antimeridian ? delta + sign * GeoMath.tau : delta

            if (antimeridian != (lambda0 >= lambda)) != (lambda1 >= lambda) {
                let arc = GeoMath.normalize(GeoMath.cross(GeoMath.cartesian(point0.0, point0.1), GeoMath.cartesian(point1.0, point1.1)))
                let intersection = GeoMath.normalize(GeoMath.cross(normal, arc))
                let flip = antimeridian != (delta >= 0)
                let phiArc = (flip ? -1.0 : 1.0) * GeoMath.asinSafe(intersection.2)
                if phi > phiArc || (phi == phiArc && (arc.0 != 0 || arc.1 != 0)) {
                    winding += flip ? 1 : -1
                }
            }
            lambda0 = lambda1; sinPhi0 = sinPhi1; cosPhi0 = cosPhi1; point0 = point1
        }
    }
    let s = sum.value
    let southPoleInside = angle < -GeoMath.epsilon || (angle < GeoMath.epsilon && s < -GeoMath.epsilon2)
    return southPoleInside != (winding & 1 != 0)
}
