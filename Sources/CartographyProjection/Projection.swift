// SPDX-License-Identifier: Apache-2.0
//
// Projection values and their stream pipeline. Raw projection formulas and the
// pipeline order (rotate → spherical clip → resample → planar clip) follow
// d3-geo 3.1.2; see THIRD_PARTY_NOTICES.md.
import CartographyCore
import Foundation

/// A raw projection: radians on the unit sphere to unscaled planar units (y up).
public protocol RawProjection: Sendable {
    /// Projects (λ, φ) in radians to unscaled planar units.
    func forward(_ lambda: Double, _ phi: Double) -> (Double, Double)
    /// The inverse, where defined; `nil` outside the projection's domain.
    func inverse(_ x: Double, _ y: Double) -> (Double, Double)?
}

/// Plate carrée: x = λ, y = φ. Debug and simple world maps.
public struct EquirectangularRaw: RawProjection {
    /// The projection.
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) { (lambda, phi) }
    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? { (x, y) }
}

/// Equal Earth (Šavrič, Patterson, Jenny 2018): equal-area pseudocylindrical world projection.
public struct EqualEarthRaw: RawProjection {
    static let a1 = 1.340264, a2 = -0.081106, a3 = 0.000893, a4 = 0.003796
    static let m = 3.0.squareRoot() / 2
    /// The projection.
    public init() {}

    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let l = GeoMath.asinSafe(Self.m * sin(phi)), l2 = l * l, l6 = l2 * l2 * l2
        return (lambda * cos(l) / (Self.m * (Self.a1 + 3 * Self.a2 * l2 + l6 * (7 * Self.a3 + 9 * Self.a4 * l2))),
                l * (Self.a1 + Self.a2 * l2 + l6 * (Self.a3 + Self.a4 * l2)))
    }

    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        var l = y, l2 = l * l, l6 = l2 * l2 * l2
        for _ in 0..<12 {
            let fy = l * (Self.a1 + Self.a2 * l2 + l6 * (Self.a3 + Self.a4 * l2)) - y
            let fpy = Self.a1 + 3 * Self.a2 * l2 + l6 * (7 * Self.a3 + 9 * Self.a4 * l2)
            let delta = fy / fpy
            l -= delta; l2 = l * l; l6 = l2 * l2 * l2
            if abs(delta) < GeoMath.epsilon2 { break }
        }
        let lambda = Self.m * x * (Self.a1 + 3 * Self.a2 * l2 + l6 * (7 * Self.a3 + 9 * Self.a4 * l2)) / cos(l)
        let phi = GeoMath.asinSafe(sin(l) / Self.m)
        guard lambda.isFinite, phi.isFinite, abs(lambda) <= .pi + 1e-9 else { return nil }
        return (lambda, phi)
    }
}

/// Orthographic azimuthal projection (a globe seen from infinity).
public struct OrthographicRaw: RawProjection {
    /// The projection.
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) { (cos(phi) * sin(lambda), sin(phi)) }
    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        let z = (x * x + y * y).squareRoot()
        guard z <= 1 + 1e-12 else { return nil }
        let c = GeoMath.asinSafe(z), sc = sin(c), cc = cos(c)
        return (atan2(x * sc, z * cc), GeoMath.asinSafe(z == 0 ? 0 : y * sc / z))
    }
}

/// Natural Earth I (Šavrič, Jenny, Patterson, Petrovič, Hurni 2011): compromise
/// pseudocylindrical world projection.
public struct NaturalEarth1Raw: RawProjection {
    /// The projection.
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let phi2 = phi * phi, phi4 = phi2 * phi2
        return (lambda * (0.8707 - 0.131979 * phi2 + phi4 * (-0.013791 + phi4 * (0.003971 * phi2 - 0.001529 * phi4))),
                phi * (1.007226 + phi2 * (0.015085 + phi4 * (-0.044475 + 0.028874 * phi2 - 0.005916 * phi4))))
    }

    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        var phi = y
        for _ in 0..<25 {
            let phi2 = phi * phi, phi4 = phi2 * phi2
            let delta = (phi * (1.007226 + phi2 * (0.015085 + phi4 * (-0.044475 + 0.028874 * phi2 - 0.005916 * phi4))) - y)
                / (1.007226 + phi2 * (0.015085 * 3 + phi4 * (-0.044475 * 7 + 0.028874 * 9 * phi2 - 0.005916 * 11 * phi4)))
            phi -= delta
            if abs(delta) <= GeoMath.epsilon { break }
        }
        let phi2 = phi * phi
        let lambda = x / (0.8707 + phi2 * (-0.131979 + phi2 * (-0.013791 + phi2 * phi2 * phi2 * (0.003971 - 0.001529 * phi2))))
        guard lambda.isFinite, phi.isFinite, abs(lambda) <= .pi + 1e-9, abs(phi) <= .pi / 2 + 1e-9 else { return nil }
        return (lambda, phi)
    }
}

/// Cylindrical equal-area with standard parallel φ0 (the conic limit for
/// parallels symmetric around the Equator).
public struct CylindricalEqualAreaRaw: RawProjection {
    let cosPhi0: Double
    /// The projection with standard parallel `phi0` in radians.
    public init(standardParallel phi0: Double) { cosPhi0 = cos(phi0) }
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) { (lambda * cosPhi0, sin(phi) / cosPhi0) }
    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        let v = y * cosPhi0
        guard abs(v) <= 1 + 1e-12 else { return nil }
        return (x / cosPhi0, GeoMath.asinSafe(v))
    }
}

/// Albers conic equal-area with two standard parallels (radians).
public struct ConicEqualAreaRaw: RawProjection {
    let n: Double, c: Double, r0: Double
    /// `nil` when the parallels are symmetric around the Equator; use
    /// ``CylindricalEqualAreaRaw`` then (see ``Projection/conicEqualArea(parallels:)``).
    public init?(_ phi0: Double, _ phi1: Double) {
        let sy0 = sin(phi0)
        n = (sy0 + sin(phi1)) / 2
        guard abs(n) >= GeoMath.epsilon else { return nil }
        c = 1 + sy0 * (2 * n - sy0)
        r0 = c.squareRoot() / n
    }

    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let r = (c - 2 * n * sin(phi)).squareRoot() / n
        let x = lambda * n
        return (r * sin(x), r0 - r * cos(x))
    }

    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        let r0y = r0 - y
        var l = atan2(x, abs(r0y)) * GeoMath.sign(r0y)
        if r0y * n < 0 { l -= .pi * GeoMath.sign(x) * GeoMath.sign(r0y) }
        let v = (c - (x * x + r0y * r0y) * n * n) / (2 * n)
        guard abs(v) <= 1 + 1e-12, abs(l / n) <= .pi + 1e-9 else { return nil }
        return (l / n, GeoMath.asinSafe(v))
    }
}

/// Lambert azimuthal equal-area (polar and regional maps; whole sphere in a disc).
public struct AzimuthalEqualAreaRaw: RawProjection {
    /// The projection.
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let cx = cos(lambda), cy = cos(phi)
        let k = (2 / (1 + cx * cy)).squareRoot()
        if k == .infinity { return (2, 0) }
        return (k * cy * sin(lambda), k * sin(phi))
    }

    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        let z = (x * x + y * y).squareRoot()
        guard z <= 2 + 1e-12 else { return nil }
        let c = 2 * GeoMath.asinSafe(z / 2), sc = sin(c), cc = cos(c)
        return (atan2(x * sc, z * cc), GeoMath.asinSafe(z == 0 ? 0 : y * sc / z))
    }
}

/// Azimuthal equidistant: every distance from the centre is true to scale, and every
/// direction at the centre is true (rings of equal distance are circles).
public struct AzimuthalEquidistantRaw: RawProjection {
    /// The projection.
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) {
        let cx = cos(lambda), cy = cos(phi)
        let c = GeoMath.acosSafe(cx * cy)
        // At the centre d3 multiplies by c itself (0), which gives the same (0, 0).
        let k = c == 0 ? 0 : c / sin(c)
        return (k * cy * sin(lambda), k * sin(phi))
    }

    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        let z = (x * x + y * y).squareRoot()
        guard z <= .pi + 1e-12 else { return nil }
        let sc = sin(z), cc = cos(z)
        return (atan2(x * sc, z * cc), GeoMath.asinSafe(z == 0 ? 0 : y * sc / z))
    }
}

/// How the sphere is cut before projecting.
public enum SphericalClipping: Sendable, Equatable {
    /// Cut along the antimeridian of the rotated sphere (cylindrical and pseudocylindrical projections).
    case antimeridian
    /// Keep only positions within `degrees` of the projection centre (horizon of a globe).
    case circle(degrees: Double)
}

/// A configured projection: raw formula, scale, translation, centre, rotation,
/// clipping, precision. Immutable; every modifier returns a new value.
///
/// Conventions match d3-geo: degrees in the API, output y grows downwards,
/// `scale` and `translate` in output units.
public struct Projection: Sendable {
    /// The admitted projection profiles.
    public enum Profile: String, Sendable, CaseIterable {
        case equirectangular, equalEarth, orthographic
        case naturalEarth1, conicEqualArea, azimuthalEqualArea
        case azimuthalEquidistant
    }

    public let raw: any RawProjection
    public private(set) var scale: Double
    public private(set) var translate: PlanarPoint = PlanarPoint(x: 480, y: 250)
    /// Centre (λ, φ) in degrees.
    public private(set) var center: (Double, Double) = (0, 0)
    /// Rotation (λ, φ, γ) in degrees.
    public private(set) var rotation: (Double, Double, Double) = (0, 0, 0)
    public private(set) var clipping: SphericalClipping = .antimeridian
    public private(set) var clipExtent: PlanarRect?
    /// Maximum deviation of resampled edges from the true curve, in output
    /// units (0 disables resampling). Default √0.5 ≈ 0.71, as in d3-geo.
    public private(set) var precision: Double = 0.5.squareRoot()

    /// A projection of `raw` at `scale` with d3-geo's defaults for everything else.
    public init(raw: any RawProjection, scale: Double) {
        self.raw = raw
        self.scale = scale
    }

    /// A profile with d3-geo's default scale, centre and clipping.
    public init(_ profile: Profile) {
        switch profile {
        case .equirectangular: self.init(raw: EquirectangularRaw(), scale: 152.63)
        case .equalEarth: self.init(raw: EqualEarthRaw(), scale: 177.158)
        case .orthographic:
            self.init(raw: OrthographicRaw(), scale: 249.5)
            clipping = .circle(degrees: 90 + GeoMath.epsilon)
        case .naturalEarth1: self.init(raw: NaturalEarth1Raw(), scale: 175.295)
        case .conicEqualArea: self = Projection.conicEqualArea(parallels: (0, 60))
        case .azimuthalEqualArea:
            self.init(raw: AzimuthalEqualAreaRaw(), scale: 124.75)
            clipping = .circle(degrees: 180 - 1e-3)
        case .azimuthalEquidistant:
            self.init(raw: AzimuthalEquidistantRaw(), scale: 79.4188)
            clipping = .circle(degrees: 180 - 1e-3)
        }
    }

    /// Albers conic equal-area with standard parallels in degrees, as
    /// d3.geoConicEqualArea().parallels(…): scale 155.424, centre (0°, 33.6442°).
    /// Parallels symmetric around the Equator fall back to cylindrical equal-area.
    public static func conicEqualArea(parallels: (Double, Double)) -> Projection {
        let p0 = parallels.0 * GeoMath.radians, p1 = parallels.1 * GeoMath.radians
        let raw: any RawProjection = ConicEqualAreaRaw(p0, p1) ?? CylindricalEqualAreaRaw(standardParallel: p0)
        return Projection(raw: raw, scale: 155.424).centered(longitude: 0, latitude: 33.6442)
    }

    /// The projection with scale `k` (output units per radian).
    public func scaled(_ k: Double) -> Projection { var p = self; p.scale = k; return p }
    /// The projection with the centre placed at (`x`, `y`).
    public func translated(x: Double, y: Double) -> Projection { var p = self; p.translate = PlanarPoint(x: x, y: y); return p }
    /// The projection centred on a geographic position in degrees.
    public func centered(longitude: Double, latitude: Double) -> Projection { var p = self; p.center = (longitude, latitude); return p }
    /// The projection with the sphere rotated by (λ, φ, γ) degrees.
    public func rotated(_ lambda: Double, _ phi: Double, _ gamma: Double = 0) -> Projection {
        var p = self; p.rotation = (lambda, phi, gamma); return p
    }
    /// The projection with a different spherical clip.
    public func clipped(_ clipping: SphericalClipping) -> Projection { var p = self; p.clipping = clipping; return p }
    /// The projection clipped to a planar rectangle (`nil` removes it).
    public func clipped(to extent: PlanarRect?) -> Projection { var p = self; p.clipExtent = extent; return p }
    /// The projection with a resampling tolerance in output units (0 disables resampling).
    public func withPrecision(_ precision: Double) -> Projection { var p = self; p.precision = precision; return p }

    // MARK: Transforms

    var sphereRotation: SphereRotation { SphereRotation(degrees: rotation.0, rotation.1, rotation.2) }

    /// Raw projection followed by scale and translation (radians in, output units out).
    func projectTransform() -> (Double, Double) -> (Double, Double) {
        let raw = self.raw, k = scale
        let lambda = GeoMath.remJS(center.0, 360) * GeoMath.radians
        let phi = GeoMath.remJS(center.1, 360) * GeoMath.radians
        let c = raw.forward(lambda, phi)
        let dx = translate.x - k * c.0, dy = translate.y + k * c.1
        return { l, p in
            let r = raw.forward(l, p)
            return (dx + k * r.0, dy - k * r.1)
        }
    }

    /// Projects one position without clipping (`nil` if not finite).
    public func project(_ c: GeoCoordinate) -> PlanarPoint? {
        let (l, p) = sphereRotation.forward(c.longitude.degrees * GeoMath.radians, c.latitude.degrees * GeoMath.radians)
        let (x, y) = projectTransform()(l, p)
        return x.isFinite && y.isFinite ? PlanarPoint(x: x, y: y) : nil
    }

    /// Inverse of `project`, where the raw projection has one. Returns degrees (λ, φ).
    public func invert(_ point: PlanarPoint) -> (longitude: Double, latitude: Double)? {
        let k = scale
        let lambda = GeoMath.remJS(center.0, 360) * GeoMath.radians
        let phi = GeoMath.remJS(center.1, 360) * GeoMath.radians
        let c = raw.forward(lambda, phi)
        let dx = translate.x - k * c.0, dy = translate.y + k * c.1
        guard let (l, p) = raw.inverse((point.x - dx) / k, (dy - point.y) / k) else { return nil }
        let (l2, p2) = sphereRotation.inverse(l, p)
        return (l2 * GeoMath.degrees, p2 * GeoMath.degrees)
    }

    /// The pipeline: radians in, output units into `sink`.
    public func stream(into sink: GeoStreamSink) -> GeoStreamSink {
        var planar: GeoStreamSink = sink
        if let clipExtent { planar = RectangleClip(clipExtent, planar) }
        let resample = ResampleStage(project: projectTransform(), delta2: precision * precision, planar)
        let clip: SphericalClip
        switch clipping {
        case .antimeridian: clip = makeAntimeridianClip(resample)
        case .circle(let degrees): clip = makeCircleClip(radius: degrees * GeoMath.radians, resample)
        }
        return RotateStage(sphereRotation, clip)
    }

    // MARK: Fitting

    /// Scale and translation so that `geometry` fills `extent` (aspect kept,
    /// centred), ignoring any clip extent while measuring. `nil` when the
    /// geometry projects to nothing or to a degenerate box.
    public func fitted(to extent: PlanarRect, _ geometry: ProjectableGeometry) -> Projection? {
        let probe = self.scaled(150).translated(x: 0, y: 0).clipped(to: nil)
        let bounds = PlanarBoundsSink()
        geometry.stream(into: probe.stream(into: bounds))
        guard let b = bounds.rect else { return nil }
        let w = extent.width, h = extent.height
        let k = min(w / b.width, h / b.height)
        guard k.isFinite, k > 0 else { return nil }
        let x = extent.x0 + (w - k * (b.x1 + b.x0)) / 2
        let y = extent.y0 + (h - k * (b.y1 + b.y0)) / 2
        return self.scaled(150 * k).translated(x: x, y: y)
    }

    /// Projects geometry into planar paths (clipped, resampled).
    public func projected(_ geometry: ProjectableGeometry) -> PlanarGeometry {
        let collector = PlanarCollector()
        geometry.stream(into: stream(into: collector))
        return collector.result
    }
}
