// SPDX-License-Identifier: Apache-2.0
//
// Adaptive resampling of great-circle edges in output units (d3-geo
// projection/resample), reimplemented in Swift. See THIRD_PARTY_NOTICES.md.
import Foundation

private let maxDepth = 16
private let cosMinDistance = cos(30 * GeoMath.radians)

/// Projects radians to output units and subdivides each edge until the
/// projected curve deviates from its chord by at most `sqrt(delta2)`.
final class ResampleStage: GeoStreamSink {
    let project: (Double, Double) -> (Double, Double)
    let delta2: Double
    let stream: GeoStreamSink

    private enum Mode { case point, line, ringFirst }
    private var mode = Mode.point
    private var inPolygon = false
    private var lambda00 = 0.0, x00 = 0.0, y00 = 0.0, a00 = 0.0, b00 = 0.0, c00 = 0.0
    private var lambda0 = 0.0, x0 = Double.nan, y0 = 0.0, a0 = 0.0, b0 = 0.0, c0 = 0.0

    init(project: @escaping (Double, Double) -> (Double, Double), delta2: Double, _ stream: GeoStreamSink) {
        self.project = project
        self.delta2 = delta2
        self.stream = stream
    }

    func point(_ lambda: Double, _ phi: Double, _ mark: Int) {
        switch mode {
        case .point:
            let p = project(lambda, phi)
            stream.point(p.0, p.1, 0)
        case .line:
            linePoint(lambda, phi)
        case .ringFirst:
            lambda00 = lambda
            linePoint(lambda, phi)
            x00 = x0; y00 = y0; a00 = a0; b00 = b0; c00 = c0
            mode = .line
        }
    }

    func lineStart() {
        x0 = .nan
        mode = inPolygon ? .ringFirst : .line
        stream.lineStart()
    }

    func lineEnd() {
        if inPolygon && delta2 > 0 {
            resampleLineTo(x0, y0, lambda0, a0, b0, c0, x00, y00, lambda00, a00, b00, c00, maxDepth)
        }
        mode = .point
        stream.lineEnd()
    }

    func polygonStart() {
        stream.polygonStart()
        inPolygon = true
    }

    func polygonEnd() {
        stream.polygonEnd()
        inPolygon = false
    }

    func sphere() { stream.sphere() }

    private func linePoint(_ lambda: Double, _ phi: Double) {
        let p = project(lambda, phi)
        guard delta2 > 0 else {
            x0 = p.0; y0 = p.1
            stream.point(p.0, p.1, 0)
            return
        }
        let c = GeoMath.cartesian(lambda, phi)
        let (px0, py0, pl0, pa0, pb0, pc0) = (x0, y0, lambda0, a0, b0, c0)
        x0 = p.0; y0 = p.1; lambda0 = lambda; a0 = c.0; b0 = c.1; c0 = c.2
        resampleLineTo(px0, py0, pl0, pa0, pb0, pc0, x0, y0, lambda0, a0, b0, c0, maxDepth)
        stream.point(x0, y0, 0)
    }

    private func resampleLineTo(_ x0: Double, _ y0: Double, _ lambda0: Double, _ a0: Double, _ b0: Double, _ c0: Double,
                                _ x1: Double, _ y1: Double, _ lambda1: Double, _ a1: Double, _ b1: Double, _ c1: Double,
                                _ depth: Int) {
        let dx = x1 - x0, dy = y1 - y0
        let d2 = dx * dx + dy * dy
        guard d2 > 4 * delta2, depth > 0 else { return }
        let depth = depth - 1
        var a = a0 + a1, b = b0 + b1, c = c0 + c1
        let m = (a * a + b * b + c * c).squareRoot()
        c /= m
        let phi2 = GeoMath.asinSafe(c)
        let lambda2 = abs(abs(c) - 1) < GeoMath.epsilon || abs(lambda0 - lambda1) < GeoMath.epsilon
            ? (lambda0 + lambda1) / 2 : atan2(b, a)
        let p = project(lambda2, phi2)
        let x2 = p.0, y2 = p.1
        let dx2 = x2 - x0, dy2 = y2 - y0
        let dz = dy * dx2 - dx * dy2
        if dz * dz / d2 > delta2
            || abs((dx * dx2 + dy * dy2) / d2 - 0.5) > 0.3
            || a0 * a1 + b0 * b1 + c0 * c1 < cosMinDistance {
            a /= m; b /= m
            resampleLineTo(x0, y0, lambda0, a0, b0, c0, x2, y2, lambda2, a, b, c, depth)
            stream.point(x2, y2, 0)
            resampleLineTo(x2, y2, lambda2, a, b, c, x1, y1, lambda1, a1, b1, c1, depth)
        }
    }
}
