// SPDX-License-Identifier: Apache-2.0
//
// The stream pipeline follows the design and algorithms of d3-geo 3.1.2
// (ISC licence, see THIRD_PARTY_NOTICES.md), reimplemented in Swift.
import Foundation

/// A receiver of geometry events: positions in radians (spherical stages) or
/// output units (planar stages).
///
/// Rings are streamed without their closing position. `mark` carries clip
/// bookkeeping between internal stages and is 0 everywhere else.
public protocol GeoStreamSink: AnyObject {
    /// A position: (λ, φ) radians or (x, y) output units.
    func point(_ x: Double, _ y: Double, _ mark: Int)
    /// A line or ring begins.
    func lineStart()
    /// A line or ring ends.
    func lineEnd()
    /// A polygon begins; its rings follow.
    func polygonStart()
    /// A polygon ends.
    func polygonEnd()
    /// The whole sphere (for outlines); planar stages never receive it.
    func sphere()
}

extension GeoStreamSink {
    /// A position with mark 0.
    public func point(_ x: Double, _ y: Double) { point(x, y, 0) }
}

/// A point in output units (y grows downwards, as in SVG).
public struct PlanarPoint: Sendable, Hashable, CustomStringConvertible {
    public var x: Double
    public var y: Double
    /// A point.
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public var description: String { "(\(x), \(y))" }
}

/// A point inside the clip stages, with its clip mark.
struct ClipPoint {
    var x: Double
    var y: Double
    var m: Int = 0
}

enum GeoMath {
    static let epsilon = 1e-6
    static let epsilon2 = 1e-12
    static let halfPi = Double.pi / 2
    static let quarterPi = Double.pi / 4
    static let tau = 2 * Double.pi
    static let radians = Double.pi / 180
    static let degrees = 180 / Double.pi

    static func acosSafe(_ x: Double) -> Double { x > 1 ? 0 : x < -1 ? .pi : Foundation.acos(x) }
    static func asinSafe(_ x: Double) -> Double { x > 1 ? halfPi : x < -1 ? -halfPi : Foundation.asin(x) }
    /// d3 `sign`: 1, -1 or 0.
    static func sign(_ x: Double) -> Double { x > 0 ? 1 : x < 0 ? -1 : 0 }
    /// JavaScript `Math.round` (halves towards +∞).
    static func roundJS(_ x: Double) -> Double { (x + 0.5).rounded(.down) }
    /// JavaScript `%` on doubles (sign of the dividend).
    static func remJS(_ x: Double, _ y: Double) -> Double { x.truncatingRemainder(dividingBy: y) }

    static func cartesian(_ lambda: Double, _ phi: Double) -> (Double, Double, Double) {
        let c = cos(phi)
        return (c * cos(lambda), c * sin(lambda), sin(phi))
    }

    static func spherical(_ v: (Double, Double, Double)) -> (Double, Double) {
        (atan2(v.1, v.0), asinSafe(v.2))
    }

    static func dot(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        a.0 * b.0 + a.1 * b.1 + a.2 * b.2
    }

    static func cross(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> (Double, Double, Double) {
        (a.1 * b.2 - a.2 * b.1, a.2 * b.0 - a.0 * b.2, a.0 * b.1 - a.1 * b.0)
    }

    static func scale(_ v: (Double, Double, Double), _ k: Double) -> (Double, Double, Double) {
        (v.0 * k, v.1 * k, v.2 * k)
    }

    static func add(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> (Double, Double, Double) {
        (a.0 + b.0, a.1 + b.1, a.2 + b.2)
    }

    static func normalize(_ v: (Double, Double, Double)) -> (Double, Double, Double) {
        let l = (v.0 * v.0 + v.1 * v.1 + v.2 * v.2).squareRoot()
        return (v.0 / l, v.1 / l, v.2 / l)
    }

    static func pointEqual(_ a: ClipPoint, _ b: ClipPoint) -> Bool {
        abs(a.x - b.x) < epsilon && abs(a.y - b.y) < epsilon
    }
}

/// Compensated (Neumaier) summation, standing in for d3-array's exact Adder.
struct CompensatedSum {
    private var sum = 0.0
    private var compensation = 0.0

    mutating func add(_ x: Double) {
        let t = sum + x
        if abs(sum) >= abs(x) { compensation += (sum - t) + x } else { compensation += (x - t) + sum }
        sum = t
    }

    var value: Double { sum + compensation }
}

/// A stage that forwards everything unchanged; subclasses override what they transform.
class PassThroughStage: GeoStreamSink {
    let next: GeoStreamSink
    init(_ next: GeoStreamSink) { self.next = next }
    func point(_ x: Double, _ y: Double, _ mark: Int) { next.point(x, y, mark) }
    func lineStart() { next.lineStart() }
    func lineEnd() { next.lineEnd() }
    func polygonStart() { next.polygonStart() }
    func polygonEnd() { next.polygonEnd() }
    func sphere() { next.sphere() }
}
