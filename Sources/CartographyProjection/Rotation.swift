// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A rotation of the sphere by Euler angles (λ, φ, γ) in radians, applied
/// before projection. Forward maps geographic to rotated positions.
public struct SphereRotation: Sendable, Equatable {
    public let lambda: Double
    public let phi: Double
    public let gamma: Double

    private let cosDeltaPhi: Double, sinDeltaPhi: Double
    private let cosDeltaGamma: Double, sinDeltaGamma: Double

    /// Angles in radians; the longitude rotation is reduced modulo 2π.
    public init(lambda: Double, phi: Double, gamma: Double = 0) {
        self.lambda = GeoMath.remJS(lambda, GeoMath.tau)
        self.phi = phi
        self.gamma = gamma
        cosDeltaPhi = cos(phi); sinDeltaPhi = sin(phi)
        cosDeltaGamma = cos(gamma); sinDeltaGamma = sin(gamma)
    }

    /// Angles in degrees, as `rotate` in d3-geo.
    public init(degrees lambda: Double, _ phi: Double, _ gamma: Double = 0) {
        self.init(lambda: GeoMath.remJS(lambda, 360) * GeoMath.radians,
                  phi: GeoMath.remJS(phi, 360) * GeoMath.radians,
                  gamma: GeoMath.remJS(gamma, 360) * GeoMath.radians)
    }

    public static let identity = SphereRotation(lambda: 0, phi: 0)

    /// Rotates (λ, φ) in radians.
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        var (l, p) = (lambda, phi)
        if self.lambda != 0 { l = Self.wrap(l + self.lambda) } else if self.phi == 0 && gamma == 0 { l = Self.wrap(l) }
        if self.phi != 0 || gamma != 0 { (l, p) = phiGamma(l, p) }
        return (l, p)
    }

    /// Undoes ``forward(_:_:)``.
    public func inverse(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        var (l, p) = (lambda, phi)
        if self.phi != 0 || gamma != 0 { (l, p) = phiGammaInverse(l, p) }
        if self.lambda != 0 { l = Self.wrap(l - self.lambda) } else if self.phi == 0 && gamma == 0 { l = Self.wrap(l) }
        return (l, p)
    }

    static func wrap(_ lambda: Double) -> Double {
        abs(lambda) > .pi ? lambda - GeoMath.roundJS(lambda / GeoMath.tau) * GeoMath.tau : lambda
    }

    private func phiGamma(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let cosPhi = cos(phi)
        let x = cos(lambda) * cosPhi, y = sin(lambda) * cosPhi, z = sin(phi)
        let k = z * cosDeltaPhi + x * sinDeltaPhi
        return (atan2(y * cosDeltaGamma - k * sinDeltaGamma, x * cosDeltaPhi - z * sinDeltaPhi),
                GeoMath.asinSafe(k * cosDeltaGamma + y * sinDeltaGamma))
    }

    private func phiGammaInverse(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let cosPhi = cos(phi)
        let x = cos(lambda) * cosPhi, y = sin(lambda) * cosPhi, z = sin(phi)
        let k = z * cosDeltaGamma - y * sinDeltaGamma
        return (atan2(y * cosDeltaGamma + z * sinDeltaGamma, x * cosDeltaPhi + k * sinDeltaPhi),
                GeoMath.asinSafe(k * cosDeltaPhi - x * sinDeltaPhi))
    }

    public static func == (a: SphereRotation, b: SphereRotation) -> Bool {
        a.lambda == b.lambda && a.phi == b.phi && a.gamma == b.gamma
    }
}

final class RotateStage: PassThroughStage {
    let rotation: SphereRotation
    init(_ rotation: SphereRotation, _ next: GeoStreamSink) {
        self.rotation = rotation
        super.init(next)
    }
    override func point(_ x: Double, _ y: Double, _ mark: Int) {
        let (l, p) = rotation.forward(x, y)
        next.point(l, p, mark)
    }
}
