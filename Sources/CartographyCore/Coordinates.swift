// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A latitude on the WGS 84 reference surface, in degrees within [-90, 90].
public struct Latitude: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// Degrees north (negative is south). Never `-0`.
    public let degrees: Double

    /// Validates a latitude in degrees. Values outside [-90, 90] are rejected, never clamped.
    public init(degrees: Double) throws(GeoError) {
        guard degrees.isFinite else { throw .nonFinite(.latitude) }
        guard degrees >= -90, degrees <= 90 else { throw .latitudeOutOfRange(degrees) }
        self.degrees = degrees == 0 ? 0 : degrees
    }

    public static let northPole = try! Latitude(degrees: 90)
    public static let southPole = try! Latitude(degrees: -90)
    public static let equator = try! Latitude(degrees: 0)

    public var radians: Double { degrees * .pi / 180 }
    /// True at exactly ±90°, where longitude carries no positional meaning.
    public var isPole: Bool { abs(degrees) == 90 }

    public static func < (a: Latitude, b: Latitude) -> Bool { a.degrees < b.degrees }
    public var description: String { "\(degrees)" }
}

/// A longitude on the WGS 84 reference surface, in degrees within [-180, 180].
///
/// Both +180 and -180 are representable: a source that places a vertex on the
/// eastern or western side of the antimeridian keeps that choice.
public struct Longitude: Sendable, Hashable, Comparable, CustomStringConvertible {
    /// Degrees east (negative is west). Never `-0`.
    public let degrees: Double

    /// Validates a longitude in degrees. Values outside [-180, 180] are rejected, never wrapped.
    public init(degrees: Double) throws(GeoError) {
        guard degrees.isFinite else { throw .nonFinite(.longitude) }
        guard degrees >= -180, degrees <= 180 else { throw .longitudeOutOfRange(degrees) }
        self.degrees = degrees == 0 ? 0 : degrees
    }

    /// Wraps any finite angle into [-180, 180). The caller asks for this explicitly.
    public init(wrapping degrees: Double) throws(GeoError) {
        guard degrees.isFinite else { throw .nonFinite(.longitude) }
        try self.init(degrees: Longitude.wrap(degrees))
    }

    public static let antimeridianWest = try! Longitude(degrees: -180)
    public static let antimeridianEast = try! Longitude(degrees: 180)
    public static let primeMeridian = try! Longitude(degrees: 0)

    public var radians: Double { degrees * .pi / 180 }
    /// True at ±180°.
    public var isAntimeridian: Bool { abs(degrees) == 180 }
    /// The same meridian in [-180, 180): +180 becomes -180.
    public var wrapped: Longitude { degrees == 180 ? .antimeridianWest : self }

    public static func < (a: Longitude, b: Longitude) -> Bool { a.degrees < b.degrees }
    public var description: String { "\(degrees)" }

    /// Wraps a finite angle into [-180, 180).
    static func wrap(_ degrees: Double) -> Double {
        if degrees >= -180 && degrees < 180 { return degrees == 0 ? 0 : degrees }   // exact when already in range
        var value = (degrees + 180).truncatingRemainder(dividingBy: 360)
        if value < 0 { value += 360 }
        let result = value - 180
        return result == 0 ? 0 : result
    }
}

/// A geodetic position: longitude and latitude in degrees on WGS 84.
///
/// Axis order is always longitude first, matching RFC 7946. Equality is
/// structural: `(180, 0)` and `(-180, 0)` are different values that denote the
/// same point; use `isSamePoint(as:)` for the spherical question.
public struct GeoCoordinate: Sendable, Hashable, CustomStringConvertible {
    public let longitude: Longitude
    public let latitude: Latitude

    /// A coordinate from already validated longitude and latitude values.
    public init(_ longitude: Longitude, _ latitude: Latitude) {
        self.longitude = longitude
        self.latitude = latitude
    }

    /// Validates both axes (degrees, longitude first).
    public init(longitude: Double, latitude: Double) throws(GeoError) {
        self.longitude = try Longitude(degrees: longitude)
        self.latitude = try Latitude(degrees: latitude)
    }

    public var isPole: Bool { latitude.isPole }

    /// Whether both values denote the same point on the sphere (poles ignore
    /// longitude; ±180 coincide).
    public func isSamePoint(as other: GeoCoordinate) -> Bool {
        guard latitude == other.latitude else { return false }
        if isPole { return true }
        return longitude.wrapped == other.longitude.wrapped
    }

    /// Whether the two points are antipodal within `tolerance` (in units of the
    /// unit-sphere dot product). Great-circle edges between them are ambiguous.
    public func isAntipodal(to other: GeoCoordinate, tolerance: Double = 1e-12) -> Bool {
        let a = unitVector, b = other.unitVector
        return a.dot(b) <= -1 + tolerance
    }

    /// Position on the unit sphere (x towards 0°E on the equator, z towards the north pole).
    public var unitVector: Vector3 {
        let lambda = longitude.radians, phi = latitude.radians
        let c = cos(phi)
        return Vector3(x: c * cos(lambda), y: c * sin(lambda), z: sin(phi))
    }

    public var description: String { "(\(longitude.degrees), \(latitude.degrees))" }
}

/// A point on or near the unit sphere, used by spherical computations.
public struct Vector3: Sendable, Equatable {
    public var x: Double, y: Double, z: Double

    /// A vector from its Cartesian components.
    public init(x: Double, y: Double, z: Double) {
        self.x = x; self.y = y; self.z = z
    }

    /// The dot product.
    public func dot(_ o: Vector3) -> Double { x * o.x + y * o.y + z * o.z }
    /// The cross product `self × o`.
    public func cross(_ o: Vector3) -> Vector3 {
        Vector3(x: y * o.z - z * o.y, y: z * o.x - x * o.z, z: x * o.y - y * o.x)
    }
    public var length: Double { (x * x + y * y + z * z).squareRoot() }
    /// The vector multiplied by `s`.
    public func scaled(_ s: Double) -> Vector3 { Vector3(x: x * s, y: y * s, z: z * s) }
    public static func + (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    public static func - (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
}
