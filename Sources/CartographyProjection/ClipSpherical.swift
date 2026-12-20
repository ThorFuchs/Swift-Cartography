// SPDX-License-Identifier: Apache-2.0
//
// Antimeridian cutting and small-circle clipping (d3-geo clip/antimeridian,
// clip/circle, circle), reimplemented in Swift. See THIRD_PARTY_NOTICES.md.
import Foundation

// MARK: - Antimeridian

func makeAntimeridianClip(_ sink: GeoStreamSink) -> SphericalClip {
    SphericalClip(sink: sink, visible: { _, _ in true }, makeLine: { AntimeridianLine($0) },
                  interpolate: antimeridianInterpolate, start: (-.pi, -GeoMath.halfPi))
}

final class AntimeridianLine: ClipLine {
    let stream: GeoStreamSink
    var lambda0 = Double.nan, phi0 = Double.nan, sign0 = Double.nan
    var isClean = 1

    init(_ stream: GeoStreamSink) { self.stream = stream }

    func lineStart() {
        stream.lineStart()
        isClean = 1
    }

    func point(_ l1: Double, _ p1: Double, _ mark: Int) {
        var lambda1 = l1
        let phi1 = p1
        let sign1: Double = lambda1 > 0 ? .pi : -.pi
        let delta = abs(lambda1 - lambda0)
        if abs(delta - .pi) < GeoMath.epsilon {
            // The line crosses a pole.
            phi0 = (phi0 + phi1) / 2 > 0 ? GeoMath.halfPi : -GeoMath.halfPi
            stream.point(lambda0, phi0, 0)
            stream.point(sign0, phi0, 0)
            stream.lineEnd()
            stream.lineStart()
            stream.point(sign1, phi0, 0)
            stream.point(lambda1, phi0, 0)
            isClean = 0
        } else if sign0 != sign1 && delta >= .pi {
            // The line crosses the antimeridian.
            if abs(lambda0 - sign0) < GeoMath.epsilon { lambda0 -= sign0 * GeoMath.epsilon }
            if abs(lambda1 - sign1) < GeoMath.epsilon { lambda1 -= sign1 * GeoMath.epsilon }
            phi0 = antimeridianIntersect(lambda0, phi0, lambda1, phi1)
            stream.point(sign0, phi0, 0)
            stream.lineEnd()
            stream.lineStart()
            stream.point(sign1, phi0, 0)
            isClean = 0
        }
        lambda0 = lambda1
        phi0 = phi1
        stream.point(lambda0, phi0, 0)
        sign0 = sign1
    }

    func lineEnd() {
        stream.lineEnd()
        lambda0 = .nan
        phi0 = .nan
    }

    func clean() -> Int { 2 - isClean }
    func polygonStart() {}
    func polygonEnd() {}
    func sphere() {}
}

private func antimeridianIntersect(_ lambda0: Double, _ phi0: Double, _ lambda1: Double, _ phi1: Double) -> Double {
    let s = sin(lambda0 - lambda1)
    guard abs(s) > GeoMath.epsilon else { return (phi0 + phi1) / 2 }
    let cosPhi0 = cos(phi0), cosPhi1 = cos(phi1)
    return atan((sin(phi0) * cosPhi1 * sin(lambda1) - sin(phi1) * cosPhi0 * sin(lambda0)) / (cosPhi0 * cosPhi1 * s))
}

private func antimeridianInterpolate(_ from: ClipPoint?, _ to: ClipPoint?, _ direction: Int, _ stream: GeoStreamSink) {
    let pi = Double.pi
    if let from, let to {
        if abs(from.x - to.x) > GeoMath.epsilon {
            let lambda: Double = from.x < to.x ? pi : -pi
            let phi = Double(direction) * lambda / 2
            stream.point(-lambda, phi, 0)
            stream.point(0, phi, 0)
            stream.point(lambda, phi, 0)
        } else {
            stream.point(to.x, to.y, 0)
        }
        return
    }
    let phi = Double(direction) * GeoMath.halfPi
    for (l, p) in [(-pi, phi), (0, phi), (pi, phi), (pi, 0), (pi, -phi), (0, -phi), (-pi, -phi), (-pi, 0), (-pi, phi)] {
        stream.point(l, p, 0)
    }
}

// MARK: - Small circle (horizon)

/// Emits a circle of `radius` around (0°, 0°) from `t0` to `t1` (or the whole circle).
func circleStream(_ stream: GeoStreamSink, radius: Double, delta: Double, direction: Int, from: ClipPoint?, to: ClipPoint?) {
    guard delta != 0 else { return }
    let cosRadius = cos(radius), sinRadius = sin(radius)
    let dir = Double(direction)
    let step = dir * delta
    var t0: Double, t1: Double
    if let from, let to {
        t0 = circleRadius(cosRadius, from)
        t1 = circleRadius(cosRadius, to)
        if direction > 0 ? t0 < t1 : t0 > t1 { t0 += dir * GeoMath.tau }
    } else {
        t0 = radius + dir * GeoMath.tau
        t1 = radius - step / 2
    }
    var t = t0
    while direction > 0 ? t > t1 : t < t1 {
        let p = GeoMath.spherical((cosRadius, -sinRadius * cos(t), -sinRadius * sin(t)))
        stream.point(p.0, p.1, 0)
        t -= step
    }
}

private func circleRadius(_ cosRadius: Double, _ point: ClipPoint) -> Double {
    var v = GeoMath.cartesian(point.x, point.y)
    v.0 -= cosRadius
    v = GeoMath.normalize(v)
    let radius = GeoMath.acosSafe(-v.1)
    let signed = -v.2 < 0 ? -radius : radius
    return GeoMath.remJS(signed + GeoMath.tau - GeoMath.epsilon, GeoMath.tau)
}

func makeCircleClip(radius: Double, _ sink: GeoStreamSink) -> SphericalClip {
    let geometry = CircleClipGeometry(radius: radius)
    return SphericalClip(sink: sink, visible: { geometry.visible($0, $1) },
                         makeLine: { CircleLine(geometry, $0) },
                         interpolate: { from, to, direction, stream in
                             circleStream(stream, radius: radius, delta: 2 * GeoMath.radians, direction: direction, from: from, to: to)
                         },
                         start: geometry.smallRadius ? (0, -radius) : (-.pi, radius - .pi))
}

struct CircleClipGeometry {
    let radius: Double
    let cr: Double
    let smallRadius: Bool
    let notHemisphere: Bool

    init(radius: Double) {
        self.radius = radius
        cr = cos(radius)
        smallRadius = cr > 0
        notHemisphere = abs(cr) > GeoMath.epsilon
    }

    func visible(_ lambda: Double, _ phi: Double) -> Bool { cos(lambda) * cos(phi) > cr }

    func code(_ lambda: Double, _ phi: Double) -> Int {
        let r = smallRadius ? radius : .pi - radius
        var code = 0
        if lambda < -r { code |= 1 } else if lambda > r { code |= 2 }
        if phi < -r { code |= 4 } else if phi > r { code |= 8 }
        return code
    }

    /// One intersection of the great circle a→b with the clip circle.
    func intersect(_ a: ClipPoint, _ b: ClipPoint) -> ClipPoint? {
        guard let (q, _) = solve(a, b) else {
            return nil
        }
        return q
    }

    /// Both intersections, when the first lies between a and b.
    func intersectTwo(_ a: ClipPoint, _ b: ClipPoint) -> (ClipPoint, ClipPoint)? {
        guard let (q, q1) = solve(a, b), let q1 else { return nil }
        var lambda0 = a.x, lambda1 = b.x, phi0 = a.y, phi1 = b.y
        if lambda1 < lambda0 { swap(&lambda0, &lambda1) }
        let delta = lambda1 - lambda0
        let polar = abs(delta - .pi) < GeoMath.epsilon
        let meridian = polar || delta < GeoMath.epsilon
        if !polar && phi1 < phi0 { swap(&phi0, &phi1) }
        let between: Bool
        if meridian {
            if polar {
                between = (phi0 + phi1 > 0) != (q.y < (abs(q.x - lambda0) < GeoMath.epsilon ? phi0 : phi1))
            } else {
                between = phi0 <= q.y && q.y <= phi1
            }
        } else {
            between = (delta > .pi) != (lambda0 <= q.x && q.x <= lambda1)
        }
        return between ? (q, q1) : nil
    }

    /// Returns (first, second) intersection; `nil` when the circles miss.
    /// For two polar points returns `a` (d3: `!two && a`) and no second point.
    private func solve(_ a: ClipPoint, _ b: ClipPoint) -> (ClipPoint, ClipPoint?)? {
        let pa = GeoMath.cartesian(a.x, a.y), pb = GeoMath.cartesian(b.x, b.y)
        let n1 = (1.0, 0.0, 0.0)
        let n2 = GeoMath.cross(pa, pb)
        let n2n2 = GeoMath.dot(n2, n2)
        let n1n2 = n2.0
        let determinant = n2n2 - n1n2 * n1n2
        if determinant == 0 { return (a, nil) }
        let c1 = cr * n2n2 / determinant
        let c2 = -cr * n1n2 / determinant
        let n1xn2 = GeoMath.cross(n1, n2)
        let A = GeoMath.add(GeoMath.scale(n1, c1), GeoMath.scale(n2, c2))
        let u = n1xn2
        let w = GeoMath.dot(A, u)
        let uu = GeoMath.dot(u, u)
        let t2 = w * w - uu * (GeoMath.dot(A, A) - 1)
        if t2 < 0 { return nil }
        let t = t2.squareRoot()
        let q = GeoMath.spherical(GeoMath.add(GeoMath.scale(u, (-w - t) / uu), A))
        let q1 = GeoMath.spherical(GeoMath.add(GeoMath.scale(u, (-w + t) / uu), A))
        return (ClipPoint(x: q.0, y: q.1), ClipPoint(x: q1.0, y: q1.1))
    }
}

final class CircleLine: ClipLine {
    let g: CircleClipGeometry
    let stream: GeoStreamSink
    var point0: ClipPoint?
    var c0 = 0
    var v0 = false
    var v00 = false
    var isClean = 1

    init(_ geometry: CircleClipGeometry, _ stream: GeoStreamSink) {
        g = geometry
        self.stream = stream
    }

    func lineStart() {
        v00 = false
        v0 = false
        isClean = 1
    }

    func point(_ lambda: Double, _ phi: Double, _ mark: Int) {
        var point1 = ClipPoint(x: lambda, y: phi)
        let v = g.visible(lambda, phi)
        let c = g.smallRadius
            ? (v ? 0 : g.code(lambda, phi))
            : (v ? g.code(lambda + (lambda < 0 ? .pi : -.pi), phi) : 0)
        if point0 == nil {
            v00 = v
            v0 = v
            if v { stream.lineStart() }
        }
        if v != v0, let p0 = point0 {
            let p2 = g.intersect(p0, point1)
            if p2 == nil || GeoMath.pointEqual(p0, p2!) || GeoMath.pointEqual(point1, p2!) {
                point1.m = 1
            }
            isClean = 0
            if v {
                // Outside going in.
                stream.lineStart()
                let q = g.intersect(point1, p0) ?? point1
                stream.point(q.x, q.y, 0)
                point0 = q
            } else {
                // Inside going out.
                let q = g.intersect(p0, point1) ?? p0
                stream.point(q.x, q.y, 2)
                stream.lineEnd()
                point0 = q
            }
        } else if g.notHemisphere, let p0 = point0, g.smallRadius != v {
            // Both ends on the same side, but the segment may cross the small circle twice.
            if c & c0 == 0, let (t0, t1) = g.intersectTwo(point1, p0) {
                isClean = 0
                if g.smallRadius {
                    stream.lineStart()
                    stream.point(t0.x, t0.y, 0)
                    stream.point(t1.x, t1.y, 0)
                    stream.lineEnd()
                } else {
                    stream.point(t1.x, t1.y, 0)
                    stream.lineEnd()
                    stream.lineStart()
                    stream.point(t0.x, t0.y, 3)
                }
            }
        }
        if v && (point0 == nil || !GeoMath.pointEqual(point0!, point1)) {
            stream.point(point1.x, point1.y, 0)
        }
        point0 = point1
        v0 = v
        c0 = c
    }

    func lineEnd() {
        if v0 { stream.lineEnd() }
        point0 = nil
    }

    func clean() -> Int { isClean | ((v00 && v0) ? 2 : 0) }
    func polygonStart() {}
    func polygonEnd() {}
    func sphere() {}
}
