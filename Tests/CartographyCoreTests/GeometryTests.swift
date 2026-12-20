// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import CartographyCore

func c(_ lon: Double, _ lat: Double) -> GeoCoordinate { try! GeoCoordinate(longitude: lon, latitude: lat) }

/// Counter-clockwise square in the lon/lat plane (interior left).
func square(_ west: Double, _ south: Double, _ size: Double) -> [GeoCoordinate] {
    [c(west, south), c(west + size, south), c(west + size, south + size), c(west, south + size), c(west, south)]
}

@Suite("Finite geometry (SC01)")
struct GeometryTests {
    // MARK: Paths

    @Test func openPathNeedsTwoPositions() throws {
        #expect(throws: GeoError.tooFewVertices(required: 2, found: 1)) {
            try GeoPath([c(0, 0)], edges: .coordinateLinear)
        }
        let path = try GeoPath([c(0, 0), c(1, 1)], edges: .coordinateLinear)
        #expect(!path.isClosed)
    }

    @Test func closedPathStaysALine() throws {
        let path = try GeoPath(square(0, 0, 1), edges: .coordinateLinear)
        #expect(path.isClosed)
        #expect(GeoGeometry.path(path).vertexCount == 5)
    }

    @Test func consecutiveDuplicatesAreRejectedNotRemoved() {
        #expect(throws: GeoError.duplicateVertex(index: 2)) {
            try GeoPath([c(0, 0), c(1, 1), c(1, 1), c(2, 2)], edges: .coordinateLinear)
        }
    }

    @Test func edgeModelDecidesWhatADuplicateIs() throws {
        // In the lon/lat plane the antimeridian sides and pole positions are distinct.
        _ = try GeoPath([c(180, 10), c(-180, 10)], edges: .coordinateLinear)
        _ = try GeoPath([c(-180, -90), c(180, -90)], edges: .coordinateLinear)
        // On the sphere they are the same point.
        #expect(throws: GeoError.duplicateVertex(index: 1)) {
            try GeoPath([c(180, 10), c(-180, 10)], edges: .greatCircle)
        }
        #expect(throws: GeoError.duplicateVertex(index: 1)) {
            try GeoPath([c(-180, -90), c(180, -90)], edges: .greatCircle)
        }
    }

    @Test func antipodalGreatCircleEdgeIsAmbiguous() throws {
        #expect(throws: GeoError.antipodalEdge(index: 1)) {
            try GeoPath([c(0, 0), c(180, 0)], edges: .greatCircle)
        }
        // Coordinate-linear has no ambiguity: the edge runs along the equator.
        _ = try GeoPath([c(0, 0), c(180, 0)], edges: .coordinateLinear)
    }

    @Test func vertexLimitIsEnforced() {
        let limits = GeometryLimits(verticesPerPart: 3)
        #expect(throws: GeoError.limitExceeded(.verticesPerPart, limit: 3)) {
            try GeoPath([c(0, 0), c(1, 0), c(2, 0), c(3, 0)], edges: .coordinateLinear, limits: limits)
        }
    }

    // MARK: Rings

    @Test func ringMustBeClosedExplicitly() throws {
        #expect(throws: GeoError.ringNotClosed) {
            try GeoRing([c(0, 0), c(1, 0), c(1, 1), c(0, 1)], edges: .coordinateLinear)
        }
        let ring = try GeoRing.closing([c(0, 0), c(1, 0), c(1, 1), c(0, 1)], edges: .coordinateLinear)
        #expect(ring.vertices.count == 5)
        #expect(ring.vertices.first == ring.vertices.last)
    }

    @Test func greatCircleRingClosesOnTheSamePointOfTheSphere() throws {
        // A cap traversed from +180 back to -180: closed on the sphere, not in the plane.
        let vs = [c(180, 70), c(90, 70), c(0, 70), c(-90, 70), c(-180, 70)]
        _ = try GeoRing(vs, edges: .greatCircle)
        #expect(throws: GeoError.ringNotClosed) { try GeoRing(vs, edges: .coordinateLinear) }
    }

    @Test func ringNeedsFourPositions() {
        #expect(throws: GeoError.tooFewVertices(required: 4, found: 3)) {
            try GeoRing([c(0, 0), c(1, 0), c(0, 0)], edges: .coordinateLinear)
        }
    }

    @Test func degenerateRingsAreRejected() {
        #expect(throws: GeoError.degenerateRing) {
            try GeoRing([c(0, 0), c(1, 0), c(2, 0), c(0, 0)], edges: .coordinateLinear)
        }
        #expect(throws: GeoError.degenerateRing) {
            try GeoRing([c(0, 0), c(10, 0), c(20, 0), c(0, 0)], edges: .greatCircle)
        }
    }

    @Test func planarOrientation() throws {
        let ccw = try GeoRing(square(0, 0, 2), edges: .coordinateLinear)
        #expect(ccw.planarSignedArea == 4)
        #expect(ccw.reversed.planarSignedArea == -4)
    }

    @Test func sphericalAreaFollowsTraversal() throws {
        // Small counter-clockwise square: the interior on the left is small.
        let small = try GeoRing(square(0, 0, 1), edges: .greatCircle)
        let expected = 1.0 * .pi / 180 * (sin(.pi / 180) - 0)    // ≈ 3.046e-4 sr
        #expect(abs(small.sphericalAreaLeft - expected) / expected < 1e-3)
        // Reversed, the left side is the rest of the sphere.
        #expect(abs(small.reversed.sphericalAreaLeft - (4 * .pi - expected)) < 1e-6)
    }

    @Test func capAroundThePoleHasItsAnalyticArea() throws {
        // Eastward along 60°N: the cap north of it is on the left.
        var ring: [GeoCoordinate] = []
        for lon in stride(from: -180.0, to: 180.0, by: 1) { ring.append(c(lon, 60)) }
        ring.append(ring[0])
        let r = try GeoRing(ring, edges: .greatCircle)
        let cap = 2 * Double.pi * (1 - sin(60 * Double.pi / 180))
        // Great-circle edges bulge poleward of the parallel, so the area is slightly smaller.
        #expect(abs(r.sphericalAreaLeft - cap) / cap < 1e-3)
        #expect(r.sphericalAreaLeft < cap)
    }

    // MARK: Polygons and places

    @Test func polygonWithHoleUsesInteriorLeft() throws {
        let shell = try GeoRing(square(0, 0, 10), edges: .coordinateLinear)
        let hole = try GeoRing(square(2, 2, 2), edges: .coordinateLinear).reversed
        let polygon = try GeoPolygon(shell: shell, holes: [hole])
        #expect(polygon.rings.count == 2)
        #expect(throws: GeoError.ringOrientation(ring: 0)) { try GeoPolygon(shell: shell.reversed) }
        #expect(throws: GeoError.ringOrientation(ring: 1)) { try GeoPolygon(shell: shell, holes: [hole.reversed]) }
    }

    @Test func orientingReportsReversedRings() throws {
        // Shapefile convention: shell clockwise, hole counter-clockwise.
        let shell = try GeoRing(square(0, 0, 10), edges: .coordinateLinear).reversed
        let hole = try GeoRing(square(2, 2, 2), edges: .coordinateLinear)
        let (polygon, reversed) = try GeoPolygon.orienting(shell: shell, holes: [hole])
        #expect(reversed == [0, 1])
        #expect(polygon.shell.planarSignedArea > 0)
        #expect(polygon.holes[0].planarSignedArea < 0)
    }

    @Test func mixedEdgeModelsAreRejected() throws {
        let linear = try GeoRing(square(0, 0, 10), edges: .coordinateLinear)
        let sphere = try GeoRing(square(2, 2, 2), edges: .greatCircle).reversed
        #expect(throws: GeoError.mixedEdgeInterpolation) { try GeoPolygon(shell: linear, holes: [sphere]) }
        let a = try GeoPolygon(shell: linear)
        let b = try GeoPolygon(shell: try GeoRing(square(20, 0, 1), edges: .greatCircle))
        #expect(throws: GeoError.mixedEdgeInterpolation) { try Place(polygons: [a, b]) }
    }

    @Test func emptyEarthAndMultipolygonAreDistinctPlaces() throws {
        #expect(Place.empty.kind == .empty)
        #expect(Place.earth.kind == .earth)
        #expect(Place.empty.polygons.isEmpty && Place.earth.polygons.isEmpty)
        #expect(throws: GeoError.emptyParts) { try Place(polygons: []) }
        // Disconnected islands.
        let a = try GeoPolygon(shell: try GeoRing(square(0, 0, 1), edges: .coordinateLinear))
        let b = try GeoPolygon(shell: try GeoRing(square(5, 5, 1), edges: .coordinateLinear))
        let islands = try Place(polygons: [a, b])
        #expect(islands.polygons.count == 2)
        #expect(islands.isStructurallyIdentical(to: try Place(polygons: [a, b])))
        #expect(!islands.isStructurallyIdentical(to: try Place(polygons: [b, a])))
        #expect(!Place.empty.isStructurallyIdentical(to: .earth))
    }

    @Test func collectionNestingIsBounded() throws {
        var g = GeoGeometry.point(GeoPoint(c(0, 0)))
        for _ in 0..<3 { g = .collection([g]) }
        #expect(g.depth == 4)
        try g.validate(limits: GeometryLimits(nestingDepth: 4))
        #expect(throws: GeoError.limitExceeded(.nestingDepth, limit: 3)) {
            try g.validate(limits: GeometryLimits(nestingDepth: 3))
        }
    }

    @Test func antarcticaStyleRingAlongTheSeamAndPole() throws {
        // Natural Earth closes Antarctica along ±180° and -90°: valid coordinate-linear edges.
        let ring = try GeoRing([c(-180, -90), c(180, -90), c(180, -84), c(0, -70), c(-180, -84), c(-180, -90)],
                               edges: .coordinateLinear)
        let polygon = try GeoPolygon(shell: ring)
        let bounds = GeoGeometry.place(Place(polygon)).planarBounds
        #expect(bounds == .region(west: -180, east: 180, south: -90, north: -70))
    }
}
