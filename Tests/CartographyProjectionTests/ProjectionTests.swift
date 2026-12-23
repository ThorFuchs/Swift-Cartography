// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import CartographyCore
import CartographyIO
@testable import CartographyProjection

private func c(_ lon: Double, _ lat: Double) -> GeoCoordinate { try! GeoCoordinate(longitude: lon, latitude: lat) }

private func loadCountry(_ code: String) throws -> GeoGeometry {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("CartographyIOTests/Fixtures/ne_50m_admin_0_\(code).geojson")
    guard case .feature(let f) = try GeoJSONDecoder().decode(Array(try Data(contentsOf: url))).content,
          let g = f.geometry else { throw CocoaError(.fileReadCorruptFile) }
    return g
}

private func allPoints(_ g: PlanarGeometry) -> [PlanarPoint] {
    g.points + g.lines.flatMap { $0 } + g.polygons.flatMap { $0.flatMap { $0 } }
}

/// Shoelace area in output units (rings as streamed, closing implicit).
private func planarArea(_ ring: [PlanarPoint]) -> Double {
    var s = 0.0
    for i in ring.indices {
        let a = ring[i], b = ring[(i + 1) % ring.count]
        s += a.x * b.y - b.x * a.y
    }
    return s / 2
}

@Suite("Projection kernel: analytic fixtures (SC02)")
struct ProjectionTests {
    @Test func equirectangularKnownPoints() throws {
        let p = Projection(.equirectangular)
        #expect(p.project(c(0, 0)) == PlanarPoint(x: 480, y: 250))
        let east = try #require(p.project(c(180, 0)))
        #expect(abs(east.x - (480 + 152.63 * .pi)) < 1e-9)
        let north = try #require(p.project(c(0, 90)))
        #expect(abs(north.y - (250 - 152.63 * .pi / 2)) < 1e-9)
    }

    @Test(arguments: Projection.Profile.allCases)
    func inverseRoundTrips(_ profile: Projection.Profile) throws {
        let p = Projection(profile).rotated(20, -10)
        for (lon, lat) in [(0.0, 0.0), (10, 20), (-30, 45), (25, -15), (5, 60)] {
            let xy = try #require(p.project(c(lon, lat)))
            let back = try #require(p.invert(xy))
            #expect(abs(back.longitude - lon) < 1e-9 && abs(back.latitude - lat) < 1e-9, "\(profile) \(lon),\(lat)")
        }
    }

    static let equalAreaProjections: [String: Projection] = [
        "equalEarth": Projection(.equalEarth),
        "conicEqualArea": Projection.conicEqualArea(parallels: (20, 50)),
        "conicEqualArea symmetric": Projection.conicEqualArea(parallels: (-30, 30)),
        "azimuthalEqualArea": Projection(.azimuthalEqualArea).rotated(-10, -40),
    ]

    @Test(arguments: equalAreaProjections.keys.sorted())
    func equalAreaProfilesPreserveArea(_ name: String) {
        // Two lat/lon cells of equal spherical area must project to equal planar area.
        func cellArea(_ lat0: Double, _ lat1: Double, width: Double) -> Double {
            var ring: [PlanarPoint] = []
            let p = Self.equalAreaProjections[name]!
            for lon in stride(from: 0.0, through: width, by: 0.5) { ring.append(p.project(c(lon, lat0))!) }
            for lat in stride(from: lat0, through: lat1, by: 0.05) { ring.append(p.project(c(width, lat))!) }
            for lon in stride(from: width, through: 0, by: -0.5) { ring.append(p.project(c(lon, lat1))!) }
            for lat in stride(from: lat1, through: lat0, by: -0.05) { ring.append(p.project(c(0, lat))!) }
            return abs(planarArea(ring))
        }
        // sin(30°) - sin(0°) = sin(90°) - sin(30°) = 0.5: same band area.
        let equator = cellArea(0, 30, width: 20)
        let polar = cellArea(30, 90, width: 20)
        #expect(abs(equator - polar) / equator < 2e-3, "\(name)")
    }

    @Test func conicParallelsAreTrueToScale() throws {
        // Along a standard parallel the east-west scale equals the nominal scale.
        let p = Projection.conicEqualArea(parallels: (30, 60)).scaled(1000)
        for lat in [30.0, 60.0] {
            let a = try #require(p.project(c(0, lat))), b = try #require(p.project(c(0.01, lat)))
            let length = ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
            let expected = 1000 * 0.01 * .pi / 180 * cos(lat * .pi / 180)
            #expect(abs(length - expected) / expected < 1e-5, "\(lat)")
        }
    }

    @Test func azimuthalEquidistantKeepsDistancesFromItsCentre() throws {
        let p = Projection(.azimuthalEquidistant).rotated(-10, -40).scaled(100)
        let centre = try #require(p.project(c(10, 40)))
        for (lon, lat) in [(10.0, 41.0), (40, 40), (-70, -20), (170, 10)] {
            let q = try #require(p.project(c(lon, lat)))
            let r = Double.pi / 180
            let cosine = sin(40 * r) * sin(lat * r) + cos(40 * r) * cos(lat * r) * cos((lon - 10) * r)
            #expect(abs(hypot(q.x - centre.x, q.y - centre.y) - 100 * acos(cosine)) < 1e-6)
        }
    }

    @Test func azimuthalEqualAreaShowsTheWholeSphereInADisc() throws {
        // Clip angle 180° − 1e-3: the outline is a circle of radius ≈ 2·scale.
        let p = Projection(.azimuthalEqualArea)
        let ring = try #require(p.projected(.sphere).polygons.first?.first)
        #expect(ring.count > 100)
        for pt in ring { #expect(abs(hypot(pt.x - 480, pt.y - 250) - 2 * 124.75) < 1e-2) }
    }

    @Test func orthographicHidesTheFarHemisphere() throws {
        let p = Projection(.orthographic)
        let far = p.projected(ProjectableGeometry(.point(GeoPoint(c(150, 10)))))
        #expect(far.isEmpty)
        let near = p.projected(ProjectableGeometry(.point(GeoPoint(c(30, 10)))))
        #expect(near.points.count == 1)
    }

    @Test func orthographicSphereOutlineIsTheHorizonCircle() throws {
        let p = Projection(.orthographic)
        let outline = p.projected(.sphere)
        let ring = try #require(outline.polygons.first?.first)
        #expect(ring.count > 100)
        for pt in ring {
            #expect(abs(hypot(pt.x - 480, pt.y - 250) - 249.5) < 1e-3)
        }
    }

    @Test func rotationRoundTrips() {
        let r = SphereRotation(degrees: 30, -45, 12)
        for (l, p) in [(0.1, 0.2), (-2.5, 1.1), (3.0, -0.7)] {
            let f = r.forward(l, p)
            let b = r.inverse(f.0, f.1)
            #expect(abs(b.0 - l) < 1e-12 && abs(b.1 - p) < 1e-12)
        }
    }

    @Test func fijiIsCutAtTheSeamAndWholeWhenCentredOnIt() throws {
        let fiji = try loadCountry("fji")
        let atGreenwich = Projection(.equalEarth).projected(ProjectableGeometry(fiji))
        let xs = allPoints(atGreenwich).map(\.x)
        // Pieces on both edges of the map.
        #expect(xs.min()! < 200 && xs.max()! > 760)
        let onSeam = Projection(.equalEarth).rotated(-180, 0).projected(ProjectableGeometry(fiji))
        let xs2 = allPoints(onSeam).map(\.x)
        #expect(xs2.max()! - xs2.min()! < 40)
    }

    @Test func antarcticaStaysOneClosedAreaAlongTheBottom() throws {
        let ata = try loadCountry("ata")
        let projected = Projection(.equirectangular).projected(ProjectableGeometry(ata))
        // The mainland reaches the southernmost source latitude and spans the full map width.
        let pts = allPoints(projected)
        let southmost = 250 + 152.63 * 89.99892578125002 * .pi / 180
        #expect(abs(pts.map(\.y).max()! - southmost) < 1e-6)
        #expect(abs(pts.map(\.x).min()! - (480 - 152.63 * .pi)) < 1e-6)
        #expect(abs(pts.map(\.x).max()! - (480 + 152.63 * .pi)) < 1e-6)
        #expect(projected.polygons.allSatisfy { $0.allSatisfy { $0.count >= 3 } })
        #expect(allPoints(projected).allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    @Test func densifiedParallelFollowsTheLatitudeAndGreatCircleBulges() throws {
        let parallel = try GeoPath([c(0, 60), c(90, 60)], edges: .coordinateLinear)
        let p = Projection(.orthographic).rotated(-45, -60)
        let densified = p.projected(ProjectableGeometry(.path(parallel), linearEdges: .densify(maximumStep: 1)))
        let latitudes = allPoints(densified).compactMap { p.invert($0)?.latitude }
        #expect(latitudes.count > 80)
        #expect(latitudes.allSatisfy { abs($0 - 60) < 0.01 })
        let arc = p.projected(ProjectableGeometry(.path(parallel), linearEdges: .asGreatCircle))
        let arcLatitudes = allPoints(arc).compactMap { p.invert($0)?.latitude }
        #expect(arcLatitudes.max()! > 65)    // the great circle runs poleward of the parallel
    }

    @Test func fittingFillsTheExtentAndKeepsAspect() throws {
        let zaf = try loadCountry("zaf")
        let extent = PlanarRect(x0: 10, y0: 20, x1: 410, y1: 220)
        let p = try #require(Projection(.equalEarth).fitted(to: extent, ProjectableGeometry(zaf)))
        let pts = allPoints(p.projected(ProjectableGeometry(zaf)))
        let x0 = pts.map(\.x).min()!, x1 = pts.map(\.x).max()!, y0 = pts.map(\.y).min()!, y1 = pts.map(\.y).max()!
        #expect(x0 >= extent.x0 - 1e-6 && x1 <= extent.x1 + 1e-6 && y0 >= extent.y0 - 1e-6 && y1 <= extent.y1 + 1e-6)
        // Touches the binding axis on both sides; centred on the other.
        let touchesX = abs(x0 - extent.x0) < 1e-6 && abs(x1 - extent.x1) < 1e-6
        let touchesY = abs(y0 - extent.y0) < 1e-6 && abs(y1 - extent.y1) < 1e-6
        #expect(touchesX || touchesY)
        #expect(abs((x0 + x1) / 2 - 210) < 1e-6 && abs((y0 + y1) / 2 - 120) < 1e-6)
        // Empty geometry cannot be fitted.
        #expect(Projection(.equalEarth).fitted(to: extent, ProjectableGeometry(.place(.empty))) == nil)
    }

    @Test func clipExtentKeepsEverythingInsideAndPreservesHoles() throws {
        let shell = try GeoRing([c(-20, -20), c(20, -20), c(20, 20), c(-20, 20), c(-20, -20)], edges: .coordinateLinear)
        let hole = try GeoRing([c(-5, -5), c(-5, 5), c(5, 5), c(5, -5), c(-5, -5)], edges: .coordinateLinear)
        let donut = GeoGeometry.place(Place(try GeoPolygon(shell: shell, holes: [hole])))
        let rect = PlanarRect(x0: 450, y0: 220, x1: 510, y1: 280)
        let projected = Projection(.equirectangular).clipped(to: rect).projected(ProjectableGeometry(donut))
        #expect(allPoints(projected).allSatisfy { $0.x >= rect.x0 - 1e-9 && $0.x <= rect.x1 + 1e-9 && $0.y >= rect.y0 - 1e-9 && $0.y <= rect.y1 + 1e-9 })
        // Frame ring plus the untouched hole.
        #expect(projected.polygons.count == 1)
        #expect(projected.polygons[0].count == 2)
    }

    @Test func outputIsAlwaysFiniteAndBounded() throws {
        // Poles, seam and degenerate edges through every profile.
        let g = GeoGeometry.collection([
            .point(GeoPoint(c(0, 90))), .point(GeoPoint(c(180, -90))),
            .path(try GeoPath([c(-180, -90), c(180, -90)], edges: .coordinateLinear)),
            .path(try GeoPath([c(179.999999, 0), c(-179.999999, 0.000001)], edges: .greatCircle)),
        ])
        for profile in Projection.Profile.allCases {
            for precision in [0.0, 0.01, 1] {
                let out = Projection(profile).withPrecision(precision).projected(ProjectableGeometry(g))
                let pts = allPoints(out)
                #expect(pts.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "\(profile)")
                #expect(pts.count < 100_000)
            }
        }
    }

    @Test func svgPathDataIsCompactAndDeterministic() {
        var g = PlanarGeometry()
        g.lines = [[PlanarPoint(x: 1, y: 2), PlanarPoint(x: 3.14159, y: -0.0001)]]
        g.polygons = [[[PlanarPoint(x: 0, y: 0), PlanarPoint(x: 10, y: 0), PlanarPoint(x: 10, y: 10)]]]
        #expect(g.svgPathData() == "M1,2L3.142,0M0,0L10,0L10,10Z")
    }
}
