// SPDX-License-Identifier: Apache-2.0
import Testing
import CartographyCore
@testable import CartographyIO

private func decode(_ text: String, _ configure: (inout GeoJSONDecoder) -> Void = { _ in }) throws(GeoJSONError) -> GeoJSONDocument {
    var decoder = GeoJSONDecoder()
    configure(&decoder)
    return try decoder.decode(text)
}

private func reason(_ text: String, _ configure: (inout GeoJSONDecoder) -> Void = { _ in }) -> GeoJSONError? {
    do {
        _ = try decode(text, configure)
        return nil
    } catch {
        return error
    }
}

@Suite("Strict JSON")
struct JSONTests {
    @Test func keepsMemberOrderAndNumberLexemes() throws {
        let value = try JSONReader.parse(Array(#"{"b":1.50,"a":[true,null,-0,1e3],"s":"\u00e9\ud83c\udf0d\n"}"#.utf8))
        guard case .object(let members) = value else { Issue.record("not an object"); return }
        #expect(members.map(\.key) == ["b", "a", "s"])
        #expect(value["b"] == .number(JSONNumber(lexeme: "1.50", double: 1.5)))
        #expect(value["s"] == .string("é🌍\n"))
        #expect(value.serialized == #"{"b":1.50,"a":[true,null,-0,1e3],"s":"é🌍\n"}"#)
    }

    @Test(arguments: [
        #"{"a":1,"a":2}"#, "[1,]", "[01]", "{'a':1}", "[1] x", #""\ud800""#, "[1.]", "[-]", "// c\n1", "\u{FEFF}[]",
    ])
    func rejectsInvalidJSON(_ text: String) {
        #expect(throws: JSONSyntaxError.self) { try JSONReader.parse(Array(text.utf8)) }
    }

    @Test func duplicateKeyIsReportedAtTheKey() {
        #expect(throws: JSONSyntaxError(offset: 7, message: "duplicate member name \"a\"")) {
            try JSONReader.parse(Array(#"{"a":1,"a":2}"#.utf8))
        }
    }

    @Test func nestingIsBounded() {
        let deep = String(repeating: "[", count: 200) + String(repeating: "]", count: 200)
        #expect(throws: JSONSyntaxError.self) { try JSONReader.parse(Array(deep.utf8)) }
    }
}

@Suite("GeoJSON adapter (SC01)")
struct GeoJSONTests {
    @Test func pointUsesLongitudeLatitudeOrder() throws {
        let doc = try decode(#"{"type":"Point","coordinates":[13.4,52.5]}"#)
        guard case .geometry(.point(let p)) = doc.content else { Issue.record("not a point"); return }
        #expect(p.coordinate.longitude.degrees == 13.4)
        #expect(p.coordinate.latitude.degrees == 52.5)
        #expect(doc.diagnostics.isEmpty)
    }

    @Test func outOfRangeCoordinatesAreRejectedWithTheirPath() {
        #expect(reason(#"{"type":"Point","coordinates":[52.5,95]}"#)
            == GeoJSONError(reason: .geometry(.latitudeOutOfRange(95)), path: "/coordinates/1"))
        #expect(reason(#"{"type":"LineString","coordinates":[[0,0],[190,0]]}"#)
            == GeoJSONError(reason: .geometry(.longitudeOutOfRange(190)), path: "/coordinates/1/0"))
        #expect(reason(#"{"type":"Point","coordinates":[1]}"#)
            == GeoJSONError(reason: .invalidPosition, path: "/coordinates"))
    }

    @Test func altitudeIsDroppedAndReportedOrRejected() throws {
        let text = #"{"type":"Point","coordinates":[8.5,47.4,408]}"#
        let doc = try decode(text)
        #expect(doc.diagnostics == [GeoJSONDiagnostic(kind: .altitudeDropped, path: "/coordinates")])
        #expect(reason(text) { $0.altitude = .reject } == GeoJSONError(reason: .altitudeNotAllowed, path: "/coordinates"))
    }

    @Test func clockwiseShellIsReorientedAndReported() throws {
        // Shell clockwise and hole counter-clockwise (shapefile style).
        let text = #"""
        {"type":"Polygon","coordinates":[
          [[0,0],[0,10],[10,10],[10,0],[0,0]],
          [[2,2],[4,2],[4,4],[2,4],[2,2]]]}
        """#
        let doc = try decode(text)
        guard case .geometry(.place(let place)) = doc.content else { Issue.record("not a place"); return }
        #expect(place.polygons[0].shell.planarSignedArea > 0)
        #expect(place.polygons[0].holes[0].planarSignedArea < 0)
        #expect(doc.diagnostics == [
            GeoJSONDiagnostic(kind: .ringReversed, path: "/coordinates/0"),
            GeoJSONDiagnostic(kind: .ringReversed, path: "/coordinates/1"),
        ])
        #expect(reason(text) { $0.winding = .requireRFC7946 }
            == GeoJSONError(reason: .orientationNotAllowed, path: "/coordinates/0"))
    }

    @Test func openRingIsRejectedNotClosed() {
        #expect(reason(#"{"type":"Polygon","coordinates":[[[0,0],[1,0],[1,1],[0,1]]]}"#)
            == GeoJSONError(reason: .geometry(.ringNotClosed), path: "/coordinates/0"))
    }

    @Test func duplicateVertexPathPointsAtThePosition() {
        #expect(reason(#"{"type":"LineString","coordinates":[[0,0],[1,1],[1,1]]}"#)
            == GeoJSONError(reason: .geometry(.duplicateVertex(index: 2)), path: "/coordinates/2"))
    }

    @Test func uncutAntimeridianCrossingIsFlaggedNotReinterpreted() throws {
        let doc = try decode(#"{"type":"LineString","coordinates":[[170,0],[-170,0]]}"#)
        #expect(doc.diagnostics == [GeoJSONDiagnostic(kind: .edgeSpansOver180Longitude, path: "/coordinates/1")])
        guard case .geometry(let g) = doc.content else { return }
        #expect(g.sphericalBounds == .region(west: -170, east: 170, south: 0, north: 0))
    }

    @Test func emptyAndNullGeometriesStayDistinct() throws {
        let doc = try decode(#"""
        {"type":"FeatureCollection","features":[
          {"type":"Feature","id":"a","geometry":null,"properties":null},
          {"type":"Feature","id":7,"geometry":{"type":"MultiPolygon","coordinates":[]},"properties":{"name":"Leer"}}]}
        """#)
        guard case .featureCollection(let features) = doc.content else { Issue.record("not a collection"); return }
        #expect(features.count == 2)
        #expect(features[0].geometry == nil)
        #expect(features[0].id == .string("a"))
        #expect(features[0].properties == nil)
        guard case .place(let place)? = features[1].geometry else { Issue.record("not a place"); return }
        #expect(place.kind == .empty)
        #expect(features[1].id == .number(JSONNumber(lexeme: "7", double: 7)))
        #expect(features[1].properties?["name"] == .string("Leer"))
    }

    @Test func featureNeedsGeometryAndPropertiesMembers() {
        #expect(reason(#"{"type":"Feature","properties":{}}"#)
            == GeoJSONError(reason: .missingMember("geometry"), path: ""))
        #expect(reason(#"{"type":"Feature","geometry":null}"#)
            == GeoJSONError(reason: .missingMember("properties"), path: ""))
    }

    @Test func unknownTypesAndLegacyCRSAreRejected() {
        #expect(reason(#"{"type":"Circle","coordinates":[0,0]}"#)
            == GeoJSONError(reason: .unknownType("Circle"), path: "/type"))
        #expect(reason(#"{"type":"Point","coordinates":[0,0],"crs":{"type":"name","properties":{"name":"EPSG:3857"}}}"#)
            == GeoJSONError(reason: .unsupportedCRS, path: "/crs"))
        #expect(reason(#"{"type":"Point","coordinates":[0,0],"crs":{"type":"name","properties":{"name":"urn:ogc:def:crs:OGC:1.3:CRS84"}}}"#) == nil)
    }

    @Test func bboxMayCrossTheAntimeridian() throws {
        let doc = try decode(#"{"type":"Point","coordinates":[179,0],"bbox":[177,-19,-178,-16]}"#)
        #expect(doc.bbox == [177, -19, -178, -16])
        #expect(reason(#"{"type":"Point","coordinates":[0,0],"bbox":[0,10,1,5]}"#)
            == GeoJSONError(reason: .invalidBBox, path: "/bbox"))
    }

    @Test func greatCircleDecodingNeedsAnExplicitInteriorSide() throws {
        #expect(reason(#"{"type":"Point","coordinates":[0,0]}"#) { $0.edges = .greatCircle }
            == GeoJSONError(reason: .invalidOptions("great-circle rings need an explicit interior side"), path: ""))
        // D3 winding: clockwise exterior has its interior on the right.
        let doc = try decode(#"{"type":"Polygon","coordinates":[[[0,0],[0,1],[1,1],[1,0],[0,0]]]}"#) {
            $0.edges = .greatCircle
            $0.winding = .interiorRight
        }
        guard case .geometry(.place(let place)) = doc.content else { Issue.record("not a place"); return }
        #expect(place.polygons[0].shell.sphericalAreaLeft < 1e-3)
    }

    @Test func geometryCollectionNestingIsBounded() {
        let nested = #"{"type":"GeometryCollection","geometries":[{"type":"GeometryCollection","geometries":[]}]}"#
        #expect(reason(nested) { $0.limits = GeometryLimits(nestingDepth: 1) }
            == GeoJSONError(reason: .geometry(.limitExceeded(.nestingDepth, limit: 1)), path: "/geometries/0"))
    }

    @Test func totalVertexLimitStopsLargeInput() {
        #expect(reason(#"{"type":"MultiPoint","coordinates":[[0,0],[1,1],[2,2]]}"#) { $0.limits = GeometryLimits(totalVertices: 2) }
            == GeoJSONError(reason: .geometry(.limitExceeded(.totalVertices, limit: 2)), path: "/coordinates/2"))
    }

    @Test func roundTripIsDeterministic() throws {
        let text = #"{"type":"Feature","id":"fj","geometry":{"type":"MultiPolygon","coordinates":[[[[177,-19],[180,-19],[180,-16],[177,-16],[177,-19]]],[[[-180,-19],[-178,-19],[-178,-16],[-180,-16],[-180,-19]]]]},"properties":{"name":"Fiji","rank":2.50}}"#
        let doc = try decode(text)
        guard case .feature(let feature) = doc.content else { Issue.record("not a feature"); return }
        let encoded = try GeoJSONEncoder().encode(feature)
        #expect(encoded == text)
        let again = try decode(encoded)
        guard case .feature(let second) = again.content else { return }
        #expect(try GeoJSONEncoder().encode(second) == encoded)
    }

    @Test func encoderRefusesWhatGeoJSONCannotSay() throws {
        #expect(throws: GeoJSONError(reason: .notRepresentable("the whole Earth has no GeoJSON form"), path: "")) {
            try GeoJSONEncoder().encode(GeoGeometry.place(.earth))
        }
        let arc = try GeoPath([GeoCoordinate(longitude: 0, latitude: 0), GeoCoordinate(longitude: 10, latitude: 0)], edges: .greatCircle)
        #expect(throws: GeoJSONError(reason: .notRepresentable("GeoJSON edges are coordinate-linear"), path: "")) {
            try GeoJSONEncoder().encode(GeoGeometry.path(arc))
        }
        #expect(try GeoJSONEncoder().encode(GeoGeometry.place(.empty)) == #"{"type":"MultiPolygon","coordinates":[]}"#)
    }

    @Test func fractionalCoordinatesRoundTripExactly() throws {
        let text = #"{"type":"Point","coordinates":[-179.99999999999991,-89.99999999999994]}"#
        guard case .geometry(let g) = try decode(text).content else { return }
        #expect(try GeoJSONEncoder().encode(g) == text)
    }
}

@Suite("GeoJSON topology policy")
struct GeoJSONTopologyTests {
    static let bowtie = #"{"type":"Polygon","coordinates":[[[0,0],[4,0],[0,2],[2,4],[0,0]]]}"#
    static let twice = #"{"type":"MultiPolygon","coordinates":[[[[0,0],[1,0],[1,1],[0,1],[0,0]]],[[[0,0],[1,0],[1,1],[0,1],[0,0]]]]}"#

    @Test func selfIntersectingPolygonIsRejectedAtItsRing() {
        do {
            _ = try decode(Self.bowtie)
            Issue.record("bowtie accepted")
        } catch {
            #expect(error.path == "/coordinates/0")
            guard case .geometry(.invalidTopology(let issue)) = error.reason else { Issue.record("\(error)"); return }
            #expect(issue.kind == .selfIntersection(polygon: 0, ring: 0))
        }
    }

    @Test func duplicatedPolygonIsReportedWhenAsked() throws {
        let doc = try decode(Self.twice) { $0.topology = .report }
        #expect(doc.diagnostics.map(\.path) == ["/coordinates/1"])
        guard case .invalidTopology(let issue) = doc.diagnostics[0].kind else { Issue.record("wrong kind"); return }
        #expect(issue.kind == .polygonsOverlap(polygon: 0, otherPolygon: 1))
    }

    @Test func uncheckedSkipsTheAudit() throws {
        let doc = try decode(Self.bowtie) { $0.topology = .unchecked }
        #expect(doc.diagnostics.isEmpty)
    }
}
