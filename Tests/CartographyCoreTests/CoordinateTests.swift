// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import CartographyCore

@Suite("Coordinates (SC01)")
struct CoordinateTests {
    @Test func validCoordinateKeepsAxisOrder() throws {
        let c = try GeoCoordinate(longitude: 13.4, latitude: 52.5)
        #expect(c.longitude.degrees == 13.4)
        #expect(c.latitude.degrees == 52.5)
    }

    @Test(arguments: [90.000001, -90.5, 180.0, -1000.0])
    func latitudeOutOfRangeIsRejected(_ value: Double) {
        #expect(throws: GeoError.latitudeOutOfRange(value)) { try Latitude(degrees: value) }
    }

    @Test(arguments: [180.0000001, -181.0, 360.0])
    func longitudeOutOfRangeIsRejectedNotWrapped(_ value: Double) {
        #expect(throws: GeoError.longitudeOutOfRange(value)) { try Longitude(degrees: value) }
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func nonFiniteValuesAreRejected(_ value: Double) {
        #expect(throws: GeoError.nonFinite(.latitude)) { try Latitude(degrees: value) }
        #expect(throws: GeoError.nonFinite(.longitude)) { try Longitude(degrees: value) }
        #expect(throws: GeoError.nonFinite(.longitude)) { try Longitude(wrapping: value) }
    }

    @Test func explicitWrappingNormalisesIntoHalfOpenRange() throws {
        #expect(try Longitude(wrapping: 190).degrees == -170)
        #expect(try Longitude(wrapping: 180).degrees == -180)
        #expect(try Longitude(wrapping: -180).degrees == -180)
        #expect(try Longitude(wrapping: 540).degrees == -180)
        #expect(try Longitude(wrapping: -190).degrees == 170)
        #expect(try Longitude(wrapping: 720).degrees == 0)
    }

    @Test func bothAntimeridianSidesAreRepresentable() throws {
        let east = try Longitude(degrees: 180), west = try Longitude(degrees: -180)
        #expect(east != west)
        #expect(east.isAntimeridian && west.isAntimeridian)
        #expect(east.wrapped == west)
        let a = try GeoCoordinate(longitude: 180, latitude: -16)
        let b = try GeoCoordinate(longitude: -180, latitude: -16)
        #expect(a != b)
        #expect(a.isSamePoint(as: b))
    }

    @Test func polesIgnoreLongitudeForSphericalIdentity() throws {
        let a = try GeoCoordinate(longitude: 0, latitude: 90)
        let b = try GeoCoordinate(longitude: 120, latitude: 90)
        #expect(a.isPole && b.isPole)
        #expect(a != b)
        #expect(a.isSamePoint(as: b))
        #expect(!a.isSamePoint(as: try GeoCoordinate(longitude: 0, latitude: -90)))
    }

    @Test func negativeZeroIsNormalised() throws {
        let c = try GeoCoordinate(longitude: -0.0, latitude: -0.0)
        #expect(c.longitude.degrees.sign == .plus)
        #expect(c.latitude.degrees.sign == .plus)
        #expect(c == (try GeoCoordinate(longitude: 0, latitude: 0)))
    }

    @Test func radiansAndUnitVector() throws {
        let c = try GeoCoordinate(longitude: 90, latitude: 0)
        #expect(abs(c.longitude.radians - .pi / 2) < 1e-15)
        let v = c.unitVector
        #expect(abs(v.x) < 1e-15 && abs(v.y - 1) < 1e-15 && abs(v.z) < 1e-15)
        #expect(abs(Latitude.northPole.radians - .pi / 2) < 1e-15)
    }

    @Test func antipodes() throws {
        let a = try GeoCoordinate(longitude: 10, latitude: 20)
        let b = try GeoCoordinate(longitude: -170, latitude: -20)
        #expect(a.isAntipodal(to: b))
        #expect(!a.isAntipodal(to: try GeoCoordinate(longitude: -170, latitude: -19)))
        #expect(Latitude.northPole > Latitude.equator)
    }
}
