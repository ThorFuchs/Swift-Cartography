// SPDX-License-Identifier: Apache-2.0
//
// Projection values and their stream pipeline. Raw projection formulas and the
// pipeline order (rotate → spherical clip → resample → planar clip) follow
// d3-geo 3.1.2; see THIRD_PARTY_NOTICES.md.
import CartographyCore
import Foundation

/// A raw projection: radians on the unit sphere to unscaled planar units (y up).
public protocol RawProjection: Sendable {
    func forward(_ lambda: Double, _ phi: Double) -> (Double, Double)
    /// The inverse, where defined; `nil` outside the projection's domain.
    func inverse(_ x: Double, _ y: Double) -> (Double, Double)?
}

/// Plate carrée: x = λ, y = φ. Debug and simple world maps.
public struct EquirectangularRaw: RawProjection {
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) { (lambda, phi) }
    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? { (x, y) }
}

/// Equal Earth (Šavrič, Patterson, Jenny 2018): equal-area pseudocylindrical world projection.
public struct EqualEarthRaw: RawProjection {
    static let a1 = 1.340264, a2 = -0.081106, a3 = 0.000893, a4 = 0.003796
    static let m = 3.0.squareRoot() / 2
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
    public init() {}
    public func forward(_ lambda: Double, _ phi: Double) -> (Double, Double) { (cos(phi) * sin(lambda), sin(phi)) }
    public func inverse(_ x: Double, _ y: Double) -> (Double, Double)? {
        let z = (x * x + y * y).squareRoot()
        guard z <= 1 + 1e-12 else { return nil }
        let c = GeoMath.asinSafe(z), sc = sin(c), cc = cos(c)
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
    public enum Profile: String, Sendable, CaseIterable {
        case equirectangular, equalEarth, orthographic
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

    public init(raw: any RawProjection, scale: Double) {
        self.raw = raw
        self.scale = scale
    }

    /// A first-wave profile with d3-geo's default scale and clipping.
    public init(_ profile: Profile) {
        switch profile {
        case .equirectangular: self.init(raw: EquirectangularRaw(), scale: 152.63)
        case .equalEarth: self.init(raw: EqualEarthRaw(), scale: 177.158)
        case .orthographic:
            self.init(raw: OrthographicRaw(), scale: 249.5)
            clipping = .circle(degrees: 90 + GeoMath.epsilon)
        }
    }

    public func scaled(_ k: Double) -> Projection { var p = self; p.scale = k; return p }
    public func translated(x: Double, y: Double) -> Projection { var p = self; p.translate = PlanarPoint(x: x, y: y); return p }
    public func centered(longitude: Double, latitude: Double) -> Projection { var p = self; p.center = (longitude, latitude); return p }
    public func rotated(_ lambda: Double, _ phi: Double, _ gamma: Double = 0) -> Projection {
        var p = self; p.rotation = (lambda, phi, gamma); return p
    }
    public func clipped(_ clipping: SphericalClipping) -> Projection { var p = self; p.clipping = clipping; return p }
    public func clipped(to extent: PlanarRect?) -> Projection { var p = self; p.clipExtent = extent; return p }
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
