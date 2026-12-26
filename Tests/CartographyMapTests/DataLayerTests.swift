// SPDX-License-Identifier: Apache-2.0
import CartographyCore
@testable import CartographyMap
import CartographyNaturalEarth
import CartographyProjection
import Foundation
import Testing

private func at(_ lon: Double, _ lat: Double) -> GeoCoordinate { try! GeoCoordinate(longitude: lon, latitude: lat) }

private func box(_ west: Double, _ south: Double, _ east: Double, _ north: Double, _ mode: BoundsSpec.LongitudeMode = .normal) -> BoundsSpec {
    try! BoundsSpec(west: west, south: south, east: east, north: north, longitudeMode: mode)
}

private func square(_ id: String, west: Double) -> DataRegion {
    let ring = [at(west, 0), at(west + 5, 0), at(west + 5, 5), at(west, 5)]
    return .area(id: id, geometry: .place(Place(try! GeoPolygon(shell: try! GeoRing.closing(ring, edges: .coordinateLinear)))))
}

private func draw(_ content: DataLayer.Content, above: String? = nil, legend: DataLegend = .automatic, extent: Extent? = nil,
                  projection: ProjectionRequest? = nil, layers: [LayerSpec]? = [], decorations: [Decoration]? = nil) throws -> ResolvedMap {
    let request = MapRequest(extent: extent, projection: projection, layers: layers, frame: frame(), decorations: decorations,
                             data: try DataLayer(content, above: above, legend: legend))
    return try plainResolver(pack: fixturePack).resolve(try Presets.expand(request))
}

private extension ResolvedMap {
    var dataItems: [SceneItem] { scene.items.filter { $0.layer == DataLayer.layerID } }
    var texts: [String] { scene.labels.map(\.text) }
}

private func area(_ g: PlanarGeometry) -> Double {
    g.polygons.reduce(0) { sum, rings in sum + rings.enumerated().reduce(0) { $0 + ($1.offset == 0 ? 1 : -1) * abs(PlanarField.signedArea($1.element)) } }
}

@Suite("Data layer: declaration")
struct DataDeclarationTests {
    static let directory = repository.appendingPathComponent("Examples/MapDiagrams")
    static let names = ["choropleth", "bivariate-choropleth", "density-contours", "hexbin", "bounding-boxes", "grid-contours", "grid-raster",
                        "voronoi", "valued-route", "vector-arrows", "spikes", "proportional-symbols", "distance-rings"]

    static func request(_ data: String, _ more: String = "") throws -> MapRequest {
        try MapWire.decodeRequest(Array(#"{"schemaVersion":1,"frame":{"width":600,"height":400}\#(more),"data":\#(data)}"#.utf8))
    }

    @Test(arguments: names)
    func examplesHaveAStableCanonicalForm(name: String) throws {
        // The engine supplies the frame; here the document gets one.
        var o = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: Self.directory.appendingPathComponent("data-\(name).map.json"))) as? [String: Any])
        o["frame"] = ["width": 800, "height": 500]
        let spec = try Presets.expand(try MapWire.decodeRequest([UInt8](try JSONSerialization.data(withJSONObject: o))))
        let canonical = try MapWire.canonical(spec)
        #expect(try MapWire.canonical(Presets.expand(MapWire.decodeRequest(Array(canonical.utf8)))) == canonical)
        #expect(canonical.contains("\"data\""))
    }

    @Test func dataAloneGetsAReferenceMapAroundIt() throws {
        let spec = try Presets.expand(try Self.request(#"{"type":"voronoi","rows":[{"site":"A","lon":1,"lat":2}]}"#))
        #expect(spec.extent == .fitData)
        #expect(spec.layers.map(\.id) == ["land", "coastlines", "boundaries"])
        #expect(spec.projection == .automatic(goal: .equalArea))
    }

    @Test(arguments: [
        (#"{"type":"pie","rows":[]}"#, "unknown data type pie"),
        (#"{"type":"hexbin","rows":[]}"#, "at least one row"),
        (#"{"type":"hexbin","rows":[{"lon":1,"lat":2,"value":3}]}"#, "value"),
        (##"{"type":"hexbin","rows":[{"lon":1,"lat":2}],"color":"#FF0000"}"##, "from a scale"),
        (#"{"type":"hexbin","rows":[{"lon":1,"lat":2}],"above":"roads"}"#, "no layer roads"),
        (#"{"type":"spikes","rows":[{"lon":1,"lat":2,"value":-1}]}"#, "not negative"),
        (#"{"type":"vectorArrows","rows":[{"lon":1,"lat":2,"direction":360,"magnitude":1}]}"#, "[0, 360)"),
        (#"{"type":"voronoi","rows":[{"site":"A","lon":1,"lat":2},{"site":"A","lon":3,"lat":2}]}"#, "site A repeated"),
        (#"{"type":"valuedRoute","rows":[{"route":"r","order":1,"lon":0,"lat":0,"value":1}]}"#, "two waypoints"),
        (#"{"type":"valuedRoute","rows":[{"route":"r","order":1,"lon":0,"lat":0,"value":1},{"route":"r","order":1,"lon":5,"lat":0,"value":1}]}"#, "order 1 repeated"),
        (#"{"type":"valuedRoute","rows":[{"route":"r","order":1,"lon":0,"lat":0,"value":1},{"route":"r","order":2,"lon":180,"lat":0,"value":1}]}"#, "antipodal"),
        (#"{"type":"gridRaster","bounds":{"west":0,"south":0,"east":2,"north":2},"columns":2,"rows":2,"values":[1,2,3]}"#, "needs 4 values"),
        (#"{"type":"choropleth","rows":[{"region":"ZAF","value":1}]}"#, "regions names the codes"),
        (#"{"type":"choropleth","regions":"iso3166-1:alpha3","rows":[{"region":"ZAF"}],"scale":{"kind":"classes","breaks":[2,1]}}"#, "rising breaks"),
        (#"{"type":"choropleth","regions":"iso3166-1:alpha3","rows":[{"region":"ZAF"}],"scale":{"kind":"diverging","midpoint":9,"domain":[0,5]}}"#, "inside the domain"),
        (#"{"type":"bivariateChoropleth","regions":"iso3166-1:alpha3","names":{"a":"x","b":"y"},"rows":[{"region":"ZAF","a":3,"b":0}]}"#, "0 to 2"),
        (#"{"type":"distanceRings","center":{"site":"A","lon":0,"lat":0}}"#, "sites or rings"),
    ])
    func contradictionsAreErrorsThatSayWhy(data: String, reason: String) throws {
        let error = #expect(throws: MapError.self) { try Presets.expand(try Self.request(data)) }
        #expect(error.map { "\($0)" }?.contains(reason) == true, "\(String(describing: error))")
    }

    @Test func fitDataAndTwinHemispheresAreRefusedWhereTheyMeanNothing() throws {
        #expect(throws: MapError.invalid("fitData needs a data layer")) {
            try Presets.expand(MapRequest(preset: PresetRef(id: "S01", version: 1), extent: .fitData, frame: frame()))
        }
        #expect(throws: MapError.self) {
            try Presets.expand(MapRequest(extent: .twinHemispheres(dividingMeridian: -20), frame: frame(), data: DataLayer(.voronoi([NamedSite("A", at(0, 0))]))))
        }
    }
}

@Suite("Data layer: drawing")
struct DataDrawingTests {
    @Test func missingIsNeitherZeroNorSilent() throws {
        let rows = [RegionValue(square("a", west: 0), value: 0), RegionValue(square("b", west: 6), value: 10), RegionValue(square("c", west: 12), value: nil)]
        let map = try draw(.choropleth(rows, scale: .automatic))
        let fills = Dictionary(uniqueKeysWithValues: map.dataItems.map { ($0.feature!.description, $0.style.fill) })
        #expect(fills["data:a"] == DataPalette().sequential.first)
        #expect(fills["data:b"] == DataPalette().sequential.last)
        #expect(fills["data:c"] == ColorScale.defaultMissing)
        #expect(map.data == DataReceipt(type: "choropleth", rows: 3, drawn: 3, clipped: 0, missing: 1))
        #expect(map.texts.contains("No data"))
    }

    @Test func aValueOnABreakBelongsToTheClassAbove() throws {
        let scale = try BoundScale(try ColorScale(.classes(breaks: [10, 20]), colors: [.rgb(1, 1, 1), .rgb(2, 2, 2), .rgb(3, 3, 3)]), values: [])
        #expect([9.99, 10, 19.99, 20].map(scale.color) == [.rgb(1, 1, 1), .rgb(2, 2, 2), .rgb(2, 2, 2), .rgb(3, 3, 3)])
    }

    @Test func aValueOutsideTheDeclaredDomainIsAnError() throws {
        let scale = try ColorScale(.sequential(domain: 0...5))
        #expect(throws: MapError.invalid("data: value 7 is outside the domain 0...5")) {
            try draw(.choropleth([RegionValue(square("a", west: 0), value: 7)], scale: scale))
        }
    }

    @Test func theMidpointOfADivergingScaleHasTheMiddleColour() throws {
        for domain in [nil, -1.0...9.0] {
            let scale = try BoundScale(try ColorScale(.diverging(midpoint: 2, domain: domain)), values: [0, 8])
            #expect(scale.color(2) == DataPalette().diverging[2])
        }
    }

    @Test func catalogRegionsKeepTheirRowsAndUnknownOnesFail() throws {
        func rows(_ codes: [String]) -> [RegionValue] { codes.enumerated().map { RegionValue(.catalog(.admin0(iso3166Alpha3: $1)), value: Double($0)) } }
        let map = try draw(.choropleth(rows(["ZAF", "FJI"]), scale: .automatic))
        #expect(map.data?.drawn == 2)
        #expect(map.dataItems.first?.style.fill == DataPalette().sequential.first)
        #expect(map.dataItems.last?.style.fill == DataPalette().sequential.last)
        #expect(throws: MapError.self) { try draw(.choropleth(rows(["ZAF", "XXX"]), scale: .automatic)) }
    }

    @Test func twoMeasuresPickTheirCell() throws {
        let rows = [RegionClasses(square("low", west: 0), a: 0, b: 0), RegionClasses(square("a", west: 6), a: 1, b: 0), RegionClasses(square("b", west: 12), a: 0, b: 1)]
        let colors: [[Paint]] = [[.rgb(1, 0, 0), .rgb(2, 0, 0)], [.rgb(3, 0, 0), .rgb(4, 0, 0)]]
        let map = try draw(.bivariateChoropleth(rows, classes: 2, names: (a: "x", b: "y"), colors: colors))
        #expect(map.dataItems.map(\.style.fill) == [.rgb(1, 0, 0), .rgb(2, 0, 0), .rgb(3, 0, 0)])
    }

    @Test func contoursEncloseTheTrueAreaAndItsHole() {
        // A cone around the middle: the band 20 ≤ r ≤ 60 is a ring.
        let field = PlanarField(width: 200, height: 200, step: 2, inDomain: { _, _ in true }) { x, y in 20 - abs(hypot(x - 100, y - 100) - 40) }
        let (region, lines) = field.region(atLeast: 0)
        #expect(region.polygons.count == 1)
        #expect(region.polygons.first?.count == 2)
        #expect(abs(area(region) - .pi * (3600 - 400)) < 0.01 * .pi * 3200)
        #expect(lines.count == 2)
    }

    @Test func contoursEndAtTheEdgeWithoutALineAlongIt() {
        let field = PlanarField(width: 100, height: 60, step: 3, inDomain: { _, _ in true }) { x, _ in x }
        let (region, lines) = field.region(atLeast: 40)
        #expect(abs(area(region) - 60 * 60) < 0.5)
        #expect(lines.count == 1)
        #expect(lines.flatMap { $0 }.allSatisfy { abs($0.x - 40) < 1e-6 })
    }

    @Test func densityIsAGaussianWithItsPeakAtOne() {
        let d = PlanarDensity([PlanarPoint(x: 100, y: 80)], bandwidth: 20, width: 200, height: 160)
        #expect(abs(d.value(100, 80) - 1) < 1e-6)
        #expect(abs(d.value(120, 80) - exp(-0.5)) < 0.01)
        #expect(abs(d.value(100, 120) - exp(-2)) < 0.01)
    }

    @Test func hexagonsCountEveryPointInTheNearestCentre() {
        var seed: UInt64 = 7
        func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40) / Double(1 << 24) }
        let points = (0..<500).map { _ in PlanarPoint(x: random() * 300, y: random() * 200) }
        let bins = MapResolver.hexagons(points, radius: 15)
        #expect(bins.reduce(0) { $0 + $1.count } == 500)
        // No point is nearer to its bin than a hexagon's corner allows.
        var counts = [Int](repeating: 0, count: bins.count)
        for p in points {
            let d = bins.map { hypot($0.center.x - p.x, $0.center.y - p.y) }
            counts[d.firstIndex(of: d.min()!)!] += 1
            #expect(d.min()! <= 15 + 1e-9)
        }
        #expect(counts == bins.map(\.count))
    }

    @Test func voronoiCellsTileTheMapByNearestSite() throws {
        let outline = [PlanarPoint(x: 0, y: 0), PlanarPoint(x: 200, y: 0), PlanarPoint(x: 200, y: 100), PlanarPoint(x: 0, y: 100)]
        let sites = (0..<12).map { PlanarPoint(x: Double(($0 * 67) % 200) + 0.5, y: Double(($0 * 41) % 100) + 0.25) }
        let cells = try MapResolver.voronoi(sites, names: sites.indices.map(String.init), within: outline)
        #expect(abs(cells.reduce(0) { $0 + abs(PlanarField.signedArea($1)) } - 20_000) < 1e-6)
        for x in stride(from: 3.0, to: 200, by: 9.7) {
            for y in stride(from: 3.0, to: 100, by: 9.1) {
                let p = PlanarPoint(x: x, y: y), d = sites.map { hypot($0.x - x, $0.y - y) }
                #expect(PlanarField.contains(cells[d.firstIndex(of: d.min()!)!], p))
            }
        }
        #expect(throws: MapError.self) { try MapResolver.voronoi([sites[0], sites[0]], names: ["a", "b"], within: outline) }
    }

    @Test func arrowsPointAlongTheBearingWithProportionalLength() throws {
        let vectors = [GeoVector(at(0, 0), direction: 0, magnitude: 10), GeoVector(at(5, 0), direction: 90, magnitude: 5), GeoVector(at(-5, 0), direction: 180, magnitude: 0)]
        let map = try draw(.vectorArrows(vectors, maximumLength: 40))
        let arrows = map.dataItems.filter { $0.kind == .line }
        #expect(arrows.count == 2)
        func reach(_ i: SceneItem) -> (Double, Double) { let a = i.outline.lines[0][0], tip = i.area.polygons[0][0][0]; return (tip.x - a.x, tip.y - a.y) }
        let north = reach(arrows[0]), east = reach(arrows[1])
        #expect(abs(north.0) < 0.5 && abs(north.1 + 40) < 0.1)
        #expect(abs(east.0 - 20) < 0.1 && abs(east.1) < 0.5)
        #expect(map.data?.drawn == 3)
    }

    @Test func symbolAreasAndSpikeHeightsAreProportional() throws {
        let sites = [SiteValue(at(0, 0), value: 4), SiteValue(at(10, 0), value: 1)]
        let radii = try draw(.proportionalSymbols(sites, maximumRadius: 20)).dataItems.filter { $0.kind == .point }.map(\.style.markerSize)
        #expect(radii == [20, 10])
        let heights = try draw(.spikes(sites, maximumHeight: 40)).dataItems.filter { $0.kind == .area }.map { $0.outline.lines[0][0].y - $0.outline.lines[0][1].y }.sorted()
        #expect(zip(heights, [10, 40]).allSatisfy { abs($0 - $1) < 1e-9 })
    }

    @Test func ringsAreCirclesAtTrueDistance() throws {
        let map = try draw(.distanceRings(center: NamedSite("Berlin", at(13.4, 52.5)), sites: [NamedSite("Paris", at(2.35, 48.86))], rings: [500, 1000]))
        #expect(map.projection.kind == "azimuthalEquidistant")
        let centre = try #require(map.dataItems.first { $0.kind == .point }?.points.first)
        let radii = map.dataItems.filter { $0.kind == .line }.map { item in item.outline.lines.flatMap { $0 }.map { hypot($0.x - centre.x, $0.y - centre.y) } }
        #expect(radii.count == 2)
        for r in radii { #expect(r.max()! - r.min()! < 0.01 * r.max()!) }
        #expect(abs(radii[1].max()! / radii[0].max()! - 2) < 1e-3)
        #expect(map.texts.contains("Paris, 876 km"))
        #expect(throws: MapError.self) {
            try draw(.distanceRings(center: NamedSite("A", at(0, 0)), sites: [], rings: [500]), projection: .equalEarth(centralMeridian: 0))
        }
    }

    @Test func gridsJoinAtTheSeamAndCoverThePoles() throws {
        let grid = try GeoGrid(bounds: box(-180, -90, 180, 90, .allLongitudes), columns: 4, rows: 2, values: [0, 1, 2, 3, 0, 1, 2, 3])
        // Halfway between the last and the first column.
        #expect(abs(try #require(grid.value(longitude: 180, latitude: 45)) - 1.5) < 1e-9)
        #expect(grid.value(longitude: -180, latitude: 45) == grid.value(longitude: 180, latitude: 45))
        #expect(grid.value(longitude: -135, latitude: 90) == 0)
        let map = try draw(.gridRaster(grid, scale: .automatic))
        #expect(map.data == DataReceipt(type: "gridRaster", rows: 8, drawn: 8, clipped: 0, missing: 0))
        let local = try GeoGrid(bounds: box(170, 0, -170, 10, .crossesAntimeridian), columns: 2, rows: 1, values: [1, 2])
        #expect(local.value(longitude: 175, latitude: 5) == 1)
        #expect(local.value(longitude: -175, latitude: 5) == 2)
        #expect(local.value(longitude: 160, latitude: 5) == nil)
    }

    @Test func aRouteColoursEachSegmentByItsStart() throws {
        let way = [RouteWaypoint(route: "r", order: 2, at(10, 0), value: 5), RouteWaypoint(route: "r", order: 1, at(0, 0), value: 0), RouteWaypoint(route: "r", order: 3, at(20, 5), value: 99)]
        let segments = try draw(.valuedRoute(way, scale: .automatic)).dataItems.filter { $0.style.strokeWidth == 2.6 }
        #expect(segments.map(\.style.stroke) == [DataPalette().sequential.first!, DataPalette().sequential.last!])
    }

    @Test func boundsMayTouchAPoleOrCrossTheAntimeridian() throws {
        for (b, lon) in [(box(20, 40, 150, 90), 80.0), (box(-40, -90, 60, -50), 0), (box(170, -20, -170, 0, .crossesAntimeridian), 180)] {
            let map = try draw(.boundingBoxes([NamedBounds("b", b)]))
            #expect(map.data?.drawn == 1)
            let place = try MapResolver.boundsPlace(b)
            #expect(place.sphericalBounds != .empty, "\(lon)")
        }
    }

    @Test func rowsOutsideTheViewAreReported() throws {
        let sites = [SiteValue(at(0, 0), value: 4), SiteValue(at(120, 0), value: 1)]
        let map = try draw(.proportionalSymbols(sites, maximumRadius: 20), extent: .bounds(box(-10, -10, 10, 10)))
        #expect(map.data == DataReceipt(type: "proportionalSymbols", rows: 2, drawn: 1, clipped: 1, missing: 0))
        let none = try draw(.proportionalSymbols([sites[1]], maximumRadius: 20), extent: .bounds(box(-10, -10, 10, 10)))
        #expect(none.diagnostics.contains("data: no row lies in the view"))
    }

    @Test func areasGoAboveTheLandAndAboveCanMoveThem() throws {
        let layers = [try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area), try LayerSpec(id: "outlines", source: .catalog(.countries), portrayal: .line)]
        let rows = [RegionValue(.catalog(.admin0(iso3166Alpha3: "ZAF")), value: 1)]
        func order(_ above: String?) throws -> [String] {
            try draw(.choropleth(rows, scale: .automatic), above: above, legend: .hidden, layers: layers, decorations: []).scene.items.map(\.layer).reduce(into: []) { if $0.last != $1 { $0.append($1) } }
        }
        #expect(try order(nil) == ["countries", "data", "outlines"])
        #expect(try order("outlines") == ["countries", "outlines", "data"])
    }

    @Test func theLegendCanBeHiddenAndNamesItsUnit() throws {
        let rows = [RegionValue(square("a", west: 0), value: 1), RegionValue(square("b", west: 6), value: 9)]
        let shown = try draw(.choropleth(rows, scale: .automatic), legend: .shown(corner: .topRight, title: "Rate", unit: "%"))
        #expect(shown.texts.contains("Rate (%)"))
        #expect(try draw(.choropleth(rows, scale: .automatic), legend: .hidden).texts.isEmpty)
    }
}
