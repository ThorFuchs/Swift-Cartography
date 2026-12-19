// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import CartographyCore
@testable import CartographyIO

/// Unmodified Natural Earth 50m countries (v5.1.2, see Fixtures/manifest.json)
/// read through the GeoJSON adapter: seams, poles, holes and archipelagos.
@Suite("Natural Earth 50m fixtures")
struct NaturalEarthFixtureTests {
    static func load(_ code: String) throws -> (GeoJSONFeature, Place, [GeoJSONDiagnostic]) {
        let url = try #require(Bundle.module.url(forResource: "Fixtures/ne_50m_admin_0_\(code)", withExtension: "geojson"))
        let doc = try GeoJSONDecoder().decode(Array(try Data(contentsOf: url)))
        guard case .feature(let feature) = doc.content, case .place(let place)? = feature.geometry else {
            throw GeoJSONError(reason: .wrongType(expected: "Feature with area"), path: "")
        }
        return (feature, place, doc.diagnostics)
    }

    @Test(arguments: ["fji", "ata", "zaf", "lso", "rus"])
    func shapefileWindingIsReorientedRingByRing(_ code: String) throws {
        let (feature, place, diagnostics) = try Self.load(code)
        let rings = place.polygons.reduce(0) { $0 + $1.rings.count }
        // Shells are clockwise and holes counter-clockwise in shapefiles: every ring is reversed and reported.
        #expect(diagnostics.count == rings)
        #expect(diagnostics.allSatisfy { $0.kind == .ringReversed })
        #expect(feature.properties?["ADM0_A3"] == .string(code.uppercased()))
        for polygon in place.polygons {
            #expect(polygon.shell.planarSignedArea > 0)
            #expect(polygon.holes.allSatisfy { $0.planarSignedArea < 0 })
        }
    }

    @Test func fijiCrossesTheAntimeridian() throws {
        let (_, fiji, _) = try Self.load("fji")
        #expect(fiji.polygons.count == 21)
        let spherical = GeoGeometry.place(fiji).sphericalBounds
        #expect(spherical.crossesAntimeridian)
        #expect(spherical.longitudeSpan < 10)
        #expect(GeoGeometry.place(fiji).planarBounds.isFullLongitude)
    }

    @Test func russiaCrossesTheAntimeridianAtChukotka() throws {
        let (_, russia, _) = try Self.load("rus")
        let bounds = GeoGeometry.place(russia).sphericalBounds
        #expect(bounds.crossesAntimeridian)
        guard case .region(let west, let east, _, let north) = bounds else { return }
        #expect(west > 15 && west < 25)       // Kaliningrad
        #expect(east > -175 && east < -165)   // Chukotka east of 180°
        #expect(north > 80)
    }

    @Test func antarcticaReachesThePoleAlongTheSeam() throws {
        let (_, antarctica, _) = try Self.load("ata")
        guard case .region(let west, let east, let south, _) = GeoGeometry.place(antarctica).planarBounds else {
            Issue.record("empty"); return
        }
        #expect(west == -180 && east == 180)
        #expect(south == -89.99892578125002)   // as in the SC03 inventory bbox
        let seamRings = antarctica.polygons.filter { p in p.shell.vertices.contains { $0.longitude.isAntimeridian } }
        #expect(!seamRings.isEmpty)
    }

    @Test func southAfricaHasLesothoAsAHole() throws {
        let (_, zaf, _) = try Self.load("zaf")
        let (_, lso, _) = try Self.load("lso")
        let holes = zaf.polygons.flatMap(\.holes)
        #expect(holes.count == 1)
        // The hole and Lesotho's shell share their vertices (same boundary, opposite roles).
        let hole = Set(holes[0].vertices)
        let lesotho = Set(lso.polygons[0].shell.vertices)
        #expect(hole == lesotho)
    }

    @Test func reEncodingKeepsTheStructure() throws {
        for code in ["fji", "zaf", "ata"] {
            let (feature, place, _) = try Self.load(code)
            let text = try GeoJSONEncoder().encode(feature)
            let again = try GeoJSONDecoder().decode(text)
            #expect(again.diagnostics.isEmpty, "already RFC 7946 wound")
            guard case .feature(let second) = again.content, case .place(let p)? = second.geometry else {
                Issue.record("not a feature"); continue
            }
            #expect(p.isStructurallyIdentical(to: place))
        }
    }
}
