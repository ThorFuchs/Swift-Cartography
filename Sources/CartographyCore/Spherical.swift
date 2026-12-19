// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Spherical computations used by validation and bounds (spherical model, not ellipsoidal).
enum Spherical {
    /// Area (steradians, in [0, 4π)) of the region to the left of a closed
    /// great-circle ring, plus the ring's winding around the pole axis.
    ///
    /// Uses the per-edge triangle sum relative to the south pole (as D3-Geo's
    /// area does), then decides which side is meant from the traversal.
    static func ringAreaLeft(_ ring: [GeoCoordinate]) -> Double {
        var sum = 0.0
        for i in 1..<ring.count {
            sum += edgeTerm(ring[i - 1], ring[i])
        }
        // `2 * sum` is the signed area of the region to the right that excludes
        // the south pole; negate for "left".
        let raw = -2 * sum
        return raw < 0 ? raw + 4 * .pi : raw
    }

    static func edgeTerm(_ a: GeoCoordinate, _ b: GeoCoordinate) -> Double {
        let phi0 = a.latitude.radians / 2 + .pi / 4
        let phi1 = b.latitude.radians / 2 + .pi / 4
        let dLambda = b.longitude.radians - a.longitude.radians
        let sign: Double = dLambda >= 0 ? 1 : -1
        let ad = sign * dLambda
        let k = sin(phi0) * sin(phi1)
        let u = cos(phi0) * cos(phi1) + k * cos(ad)
        let v = k * sign * sin(ad)
        return atan2(v, u)
    }

    /// Sum of signed longitude steps (degrees, each wrapped to (-180, 180]).
    /// ±360 means the ring winds once around the pole axis.
    static func longitudeWinding(_ ring: [GeoCoordinate]) -> Double {
        var total = 0.0
        for i in 1..<ring.count {
            total += signedDelta(ring[i - 1].longitude.degrees, ring[i].longitude.degrees)
        }
        return total
    }

    /// Signed shortest longitude step from `a` to `b`, in (-180, 180].
    static func signedDelta(_ a: Double, _ b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }

    /// Minimum and maximum latitude (degrees) along the minor great-circle arc a→b.
    static func arcLatitudeRange(_ a: GeoCoordinate, _ b: GeoCoordinate) -> (Double, Double) {
        let pa = a.unitVector, pb = b.unitVector
        var lo = min(a.latitude.degrees, b.latitude.degrees)
        var hi = max(a.latitude.degrees, b.latitude.degrees)
        let normal = pa.cross(pb)
        let n = normal.length
        guard n > 1e-15 else { return (lo, hi) }
        // p(t) = pa cos t + u sin t, t in [0, theta]
        let u = normal.cross(pa).scaled(1 / n)
        let theta = atan2(n, pa.dot(pb))
        let tMax = atan2(u.z, pa.z)
        for t in [tMax, tMax + .pi, tMax - .pi] where t > 0 && t < theta {
            let z = pa.z * cos(t) + u.z * sin(t)
            let degrees = asin(max(-1, min(1, z))) * 180 / .pi
            lo = min(lo, degrees)
            hi = max(hi, degrees)
        }
        return (lo, hi)
    }
}
