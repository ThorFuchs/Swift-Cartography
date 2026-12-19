// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import CartographyCore

@Suite("Bounds, seams and poles (SC01)")
struct BoundsTests {
    @Test func emptyGeometryHasEmptyBounds() {
        #expect(GeoGeometry.place(.empty).sphericalBounds == .empty)
        #expect(GeoGeometry.collection([]).planarBounds == .empty)
        #expect(GeoGeometry.place(.earth).sphericalBounds == .region(west: -180, east: 180, south: -90, north: 90))
    }

    @Test func pointBounds() {
        let g = GeoGeometry.point(GeoPoint(c(13.4, 52.5)))
        #expect(g.sphericalBounds == .region(west: 13.4, east: 13.4, south: 52.5, north: 52.5))
        #expect(g.planarBounds == g.sphericalBounds)
    }

    @Test func sameVerticesDifferentEdgesDifferentBounds() throws {
        let vertices = [c(170, -10), c(-170, -10)]
        let linear = GeoGeometry.path(try GeoPath(vertices, edges: .coordinateLinear))
        let arc = GeoGeometry.path(try GeoPath(vertices, edges: .greatCircle))
        // Coordinate-linear runs the long way, through 0°.
        #expect(linear.sphericalBounds == .region(west: -170, east: 170, south: -10, north: -10))
        // The great circle crosses the antimeridian and bulges towards the pole.
        guard case .region(let w, let e, let s, let n) = arc.sphericalBounds else { Issue.record("empty"); return }
        #expect(w == 170 && e == -170)
        #expect(n == -10)
        #expect(s < -10.1)
        #expect(arc.sphericalBounds.crossesAntimeridian)
        #expect(abs(arc.sphericalBounds.longitudeSpan - 20) < 1e-12)
    }

    @Test func fijiCutAtTheAntimeridianGivesACrossingBox() throws {
        let east = try GeoPolygon(shell: try GeoRing([c(177, -19), c(180, -19), c(180, -16), c(177, -16), c(177, -19)],
                                                      edges: .coordinateLinear))
        let west = try GeoPolygon(shell: try GeoRing([c(-180, -19), c(-178, -19), c(-178, -16), c(-180, -16), c(-180, -19)],
                                                      edges: .coordinateLinear))
        let fiji = GeoGeometry.place(try Place(polygons: [east, west]))
        #expect(fiji.sphericalBounds == .region(west: 177, east: -178, south: -19, north: -16))
        #expect(fiji.planarBounds == .region(west: -180, east: 180, south: -19, north: -16))
    }

    @Test func pointsAcrossTheSeamUseTheSmallestArc() {
        let g = GeoGeometry.multiPoint([GeoPoint(c(179, 0)), GeoPoint(c(-179, 1)), GeoPoint(c(178, 2))])
        #expect(g.sphericalBounds == .region(west: 178, east: -179, south: 0, north: 2))
    }

    @Test func pathEndingOnTheEasternAntimeridianKeepsPlus180() throws {
        let g = GeoGeometry.path(try GeoPath([c(170, 0), c(180, 0)], edges: .coordinateLinear))
        #expect(g.sphericalBounds == .region(west: 170, east: 180, south: 0, north: 0))
    }

    @Test func capAroundTheNorthPoleCoversAllLongitudes() throws {
        var ring: [GeoCoordinate] = []
        for lon in stride(from: -180.0, to: 180.0, by: 30) { ring.append(c(lon, 70)) }
        ring.append(ring[0])
        let cap = try GeoPolygon(shell: try GeoRing(ring, edges: .greatCircle))
        let bounds = GeoGeometry.place(Place(cap)).sphericalBounds
        #expect(bounds == .region(west: -180, east: 180, south: 70, north: 90))
        // Westward, the same ring bounds everything south of it.
        let south = try GeoPolygon(shell: try GeoRing(ring.reversed(), edges: .greatCircle))
        guard case .region(let w, let e, let s, let n) = GeoGeometry.place(Place(south)).sphericalBounds else {
            Issue.record("empty"); return
        }
        #expect(w == -180 && e == 180 && s == -90)
        #expect(n > 70 && n < 71)    // edges bulge poleward
    }

    @Test func complementOfASmallRingContainsBothPoles() throws {
        let small = try GeoRing(square(0, 0, 1), edges: .greatCircle)
        let inside = GeoGeometry.place(Place(try GeoPolygon(shell: small)))
        guard case .region(let w, let e, let s, let n) = inside.sphericalBounds else { Issue.record("empty"); return }
        #expect(w == 0 && e == 1 && s == 0)
        #expect(n > 1 && n < 1.0001)
        let outside = GeoGeometry.place(Place(try GeoPolygon(shell: small.reversed)))
        #expect(outside.sphericalBounds == .region(west: -180, east: 180, south: -90, north: 90))
    }

    @Test func linearRangeCoveringAllLongitudesIsFull() throws {
        let g = GeoGeometry.path(try GeoPath([c(-180, 10), c(180, 10)], edges: .coordinateLinear))
        #expect(g.sphericalBounds == .region(west: -180, east: 180, south: 10, north: 10))
        #expect(g.sphericalBounds.isFullLongitude)
    }
}
