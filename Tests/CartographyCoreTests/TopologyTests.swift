// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import CartographyCore

private func ring(_ points: [(Double, Double)], _ edges: EdgeInterpolation = .coordinateLinear) throws -> GeoRing {
    try GeoRing.closing(points.map { c($0.0, $0.1) }, edges: edges)
}

/// A clockwise square (a hole under interior-left).
private func hole(_ west: Double, _ south: Double, _ size: Double, _ edges: EdgeInterpolation = .coordinateLinear) throws -> GeoRing {
    try GeoRing(square(west, south, size).reversed(), edges: edges)
}

private func polygon(_ shell: [(Double, Double)], holes: [GeoRing] = [], _ edges: EdgeInterpolation = .coordinateLinear) throws -> GeoPolygon {
    try GeoPolygon(shell: ring(shell, edges), holes: holes)
}

private func kinds(_ issues: [TopologyIssue]) -> [TopologyIssue.Kind] { issues.map(\.kind) }

@Suite("Topology (simple rings, nesting)")
struct TopologyTests {
    static let box: [(Double, Double)] = [(0, 0), (4, 0), (4, 4), (0, 4)]

    @Test(arguments: EdgeInterpolation.allCases)
    func shellWithHoleIsValid(edges: EdgeInterpolation) throws {
        let p = try polygon(Self.box, holes: [hole(1, 1, 2, edges)], edges)
        #expect(p.topologyIssues().isEmpty)
        try p.validateTopology()
    }

    @Test(arguments: EdgeInterpolation.allCases)
    func bowtieIntersectsItself(edges: EdgeInterpolation) throws {
        let p = try polygon([(0, 0), (4, 0), (0, 2), (2, 4)], edges)
        let issues = p.topologyIssues()
        #expect(kinds(issues) == [.selfIntersection(polygon: 0, ring: 0)])
        if edges == .coordinateLinear {
            #expect(abs(issues[0].location.longitude.degrees - 0.8) < 1e-12)
            #expect(abs(issues[0].location.latitude.degrees - 1.6) < 1e-12)
        }
        #expect(throws: GeoError.invalidTopology(issues[0])) { try p.validateTopology() }
    }

    @Test func ringTouchingItselfAtAVertexIsInvalid() throws {
        let p = try polygon([(0, 0), (4, 0), (4, 4), (2, 0), (0, 4)])
        #expect(kinds(p.topologyIssues()) == [.selfIntersection(polygon: 0, ring: 0)])
        #expect(p.topologyIssues()[0].location == c(2, 0))
    }

    @Test func spikeDoublingBackIsInvalid() throws {
        let p = try polygon([(0, 0), (4, 0), (4, 4), (4, 6), (4, 5), (0, 4)])
        #expect(kinds(p.topologyIssues()) == [.selfIntersection(polygon: 0, ring: 0)])
    }

    @Test(arguments: EdgeInterpolation.allCases)
    func holeOutsideTheShell(edges: EdgeInterpolation) throws {
        let p = try polygon(Self.box, holes: [hole(10, 10, 1, edges)], edges)
        #expect(kinds(p.topologyIssues()) == [.holeOutsideShell(polygon: 0, hole: 1)])
    }

    @Test(arguments: EdgeInterpolation.allCases)
    func holeCrossingTheShell(edges: EdgeInterpolation) throws {
        let p = try polygon(Self.box, holes: [hole(3, 1, 2, edges)], edges)
        #expect(kinds(p.topologyIssues()) == [.ringsCross(polygon: 0, ring: 0, otherRing: 1)])
    }

    @Test(arguments: EdgeInterpolation.allCases)
    func holeInsideAnotherHole(edges: EdgeInterpolation) throws {
        let p = try polygon(Self.box, holes: [hole(1, 1, 2, edges), hole(1.5, 1.5, 0.5, edges)], edges)
        #expect(kinds(p.topologyIssues()) == [.holesNested(polygon: 0, hole: 2, otherHole: 1)])
    }

    @Test func holeTouchingTheShellAtOnePointIsValid() throws {
        let touching = try GeoRing([c(2, 0), c(1, 1), c(3, 1), c(2, 0)], edges: .coordinateLinear)
        let p = try polygon(Self.box, holes: [touching])
        #expect(p.topologyIssues().isEmpty)
    }

    @Test func holeSharingAnEdgeStretchWithTheShellIsInvalid() throws {
        let sharing = try GeoRing([c(1, 0), c(1, 1), c(3, 1), c(3, 0), c(1, 0)], edges: .coordinateLinear)
        let p = try polygon(Self.box, holes: [sharing])
        #expect(kinds(p.topologyIssues()) == [.ringsCross(polygon: 0, ring: 0, otherRing: 1)])
    }

    @Test(arguments: EdgeInterpolation.allCases)
    func overlappingAndNestedPolygonsOfAPlace(edges: EdgeInterpolation) throws {
        let a = try polygon(Self.box, edges)
        let crossing = try polygon([(3, 3), (6, 3), (6, 6), (3, 6)], edges)
        let nested = try polygon([(1, 1), (2, 1), (2, 2), (1, 2)], edges)
        let apart = try polygon([(10, 10), (11, 10), (11, 11), (10, 11)], edges)
        #expect(kinds(try Place(polygons: [a, crossing]).topologyIssues()) == [.polygonsOverlap(polygon: 0, otherPolygon: 1)])
        #expect(kinds(try Place(polygons: [nested, a]).topologyIssues()) == [.polygonsOverlap(polygon: 0, otherPolygon: 1)])
        #expect(try Place(polygons: [a, apart]).topologyIssues().isEmpty)
    }

    @Test func islandInALakeIsValid() throws {
        let lake = try polygon(Self.box, holes: [hole(1, 1, 2)])
        let island = try polygon([(1.5, 1.5), (2.5, 1.5), (2.5, 2.5), (1.5, 2.5)])
        #expect(try Place(polygons: [lake, island]).topologyIssues().isEmpty)
    }

    @Test func polygonsTouchingAtACornerAreValid() throws {
        let a = try polygon(Self.box)
        let b = try polygon([(4, 4), (6, 4), (6, 6), (4, 6)])
        #expect(try Place(polygons: [a, b]).topologyIssues().isEmpty)
    }

    @Test func greatCircleCapAroundThePoleWithAHole() throws {
        // Counter-clockwise seen from above the north pole: the cap north of 60° is on the left.
        let cap = try ring([(0, 60), (90, 60), (180, 60), (-90, 60)], .greatCircle)
        let inside = try hole(10, 80, 5, .greatCircle)
        let outside = try hole(10, 10, 5, .greatCircle)
        #expect(try GeoPolygon(shell: cap, holes: [inside]).topologyIssues().isEmpty)
        #expect(kinds(try GeoPolygon(shell: cap, holes: [outside]).topologyIssues()) == [.holeOutsideShell(polygon: 0, hole: 1)])
    }

    @Test func edgeModelDecidesWhetherRingsCross() throws {
        // In the lon/lat plane the hole sits well inside the shell. As great-circle
        // arcs the shell's southern edge along 50° (100° of longitude) bows north to
        // about 61.6°, above the whole hole, which is then outside the shell.
        let shell: [(Double, Double)] = [(0, 50), (100, 50), (100, 61), (0, 61)]
        let h: [(Double, Double)] = [(40, 60.5), (60, 60.5), (60, 55), (40, 55)]
        let linear = try GeoPolygon(shell: ring(shell), holes: [ring(h)])
        #expect(linear.topologyIssues().isEmpty)
        let sphere = try GeoPolygon(shell: ring(shell, .greatCircle), holes: [ring(h, .greatCircle)])
        #expect(kinds(sphere.topologyIssues()) == [.holeOutsideShell(polygon: 0, hole: 1)])
    }

    @Test func limitStopsEarly() throws {
        let p = try polygon(Self.box, holes: [hole(10, 10, 1), hole(20, 20, 1), hole(30, 30, 1)])
        #expect(p.topologyIssues().count == 3)
        #expect(p.topologyIssues(limit: 1).count == 1)
    }

    @Test func largeRingStaysFast() throws {
        let n = 200_000
        let points = (0..<n).map { i -> GeoCoordinate in
            let t = Double(i) / Double(n) * 2 * .pi
            return c(100 * cos(t), 60 * sin(t) + 0.5 * sin(37 * t))
        }
        let p = try GeoPolygon(shell: GeoRing.closing(points, edges: .coordinateLinear))
        let start = Date()
        #expect(p.topologyIssues().isEmpty)
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func geometryWithoutAreasHasNoIssues() throws {
        let path = try GeoPath([c(0, 0), c(2, 2), c(2, 0), c(0, 2)], edges: .coordinateLinear)
        #expect(GeoGeometry.path(path).topologyIssues().isEmpty)
        #expect(Place.earth.topologyIssues().isEmpty)
    }
}
