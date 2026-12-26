// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO
@testable import CartographyMap
import CartographyNaturalEarth
import CartographyProjection
import Foundation
import Testing

let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// A resolver of the plain finish, whose drawings the goldens and most tests hold.
func plainResolver(pack: NaturalEarthPack, inputs: [String: [AuthorFeature]] = [:]) -> MapResolver {
    var resolver = MapResolver(pack: pack, inputs: inputs)
    resolver.finish = .plain
    return resolver
}

func plainResolver(inputs: [String: [AuthorFeature]] = [:]) -> MapResolver {
    var resolver = MapResolver(inputs: inputs)
    resolver.finish = .plain
    return resolver
}

let fixturePack: NaturalEarthPack = {
    let url = repository.appendingPathComponent("Tests/CartographyNaturalEarthTests/Fixtures/natural-earth-v5.1.2-fixture-50m-r2.scpack")
    return try! NaturalEarthPack(bytes: [UInt8](try! Data(contentsOf: url)))
}()

func example(_ name: String, wave: String = "SC05") throws -> [UInt8] {
    [UInt8](try Data(contentsOf: repository.appendingPathComponent("Examples/MapDeclarations/\(wave)/\(name).json")))
}

func frame(_ w: Double = 600, _ h: Double = 400, padding: Double = 20) -> MapFrame { try! MapFrame(width: w, height: h, unit: .pt, padding: padding) }

@Suite("SC05 declarations")
struct DeclarationTests {
    @Test(arguments: ["world-political", "regional-europe", "country-outline-zaf", "country-locator-zaf", "pacific-fiji", "point-path-route"])
    func examplesDecodeExpandAndCanonicalizeStably(name: String) throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example(name)))
        let canonical = try MapWire.canonical(spec)
        // Canonical JSON is itself a valid request and expands to the same canonical spec.
        let again = try Presets.expand(try MapWire.decodeRequest(Array(canonical.utf8)))
        #expect(try MapWire.canonical(again) == canonical)
    }

    @Test func nativeAndWireRequestsExpandToTheSameSpec() throws {
        let native = MapRequest(preset: PresetRef(id: "S07", version: 1),
                                subject: .features([.admin0(iso3166Alpha3: "ZAF")]),
                                frame: try MapFrame(width: 600, height: 520, unit: .pt, padding: 24))
        let wire = try MapWire.decodeRequest(try example("country-outline-zaf"))
        #expect(try MapWire.canonical(Presets.expand(native)) == MapWire.canonical(Presets.expand(wire)))
    }

    @Test func presetListsAreReplacedNotMerged() throws {
        var request = MapRequest(preset: PresetRef(id: "S01", version: 1), frame: frame())
        #expect(try Presets.expand(request).layers.map(\.id) == ["land", "coastlines"])
        request.layers = []
        #expect(try Presets.expand(request).layers.isEmpty)
        request.decorations = [.sphereOutline]
        #expect(try Presets.expand(request).decorations == [.sphereOutline])
    }

    @Test func presetRulesAreEnforced() throws {
        #expect(throws: MapError.self) { try Presets.expand(MapRequest(preset: PresetRef(id: "S07", version: 1), frame: frame())) }
        #expect(throws: MapError.unsupported("preset S07 version 2 (admitted: S01, S02, S03, S04, S07, S08, S09, S11, S12, S19 at version 1)")) {
            try Presets.expand(MapRequest(preset: PresetRef(id: "S07", version: 2), frame: frame()))
        }
        #expect(throws: MapError.invalid("preset S11 needs an explicit extent and layers")) {
            try Presets.expand(MapRequest(preset: PresetRef(id: "S11", version: 1), extent: .world, frame: frame()))
        }
        let land = try LayerSpec(id: "a", source: .catalog(.land), portrayal: .area)
        #expect(throws: MapError.invalid("layer id a repeated")) {
            try Presets.expand(MapRequest(subject: .world, extent: .world, layers: [land, land], frame: frame()))
        }
    }

    @Test func wireRejectsWhatItDoesNotKnow() {
        func decode(_ s: String) throws(MapError) -> MapRequest { try MapWire.decodeRequest(Array(s.utf8)) }
        let f = #""frame":{"width":100,"height":100}"#
        #expect(throws: MapError.wire(path: "$.colour", reason: "unknown member")) { try decode(#"{"schemaVersion":1,\#(f),"colour":"red"}"#) }
        #expect(throws: MapError.wire(path: "$.theme", reason: "null is not a value (omit the member instead)")) { try decode(#"{"schemaVersion":1,\#(f),"theme":null}"#) }
        #expect(throws: MapError.wire(path: "$.schemaVersion", reason: "unsupported schema version 2")) { try decode(#"{"schemaVersion":2,\#(f)}"#) }
        #expect(throws: MapError.self) { try decode(#"{"schemaVersion":1,"schemaVersion":1,\#(f)}"#) }   // duplicate key
        #expect(throws: MapError.unsupported("projection lambertConformalConic (admitted: equalEarth, equirectangular, orthographic, naturalEarth1, albers, azimuthalEqualArea, azimuthalEquidistant, automatic)")) {
            try decode(#"{"schemaVersion":1,\#(f),"projection":{"kind":"lambertConformalConic"}}"#)
        }
        #expect(throws: MapError.wire(path: "$.extent.bounds", reason: "invalid declaration: normal bounds need west < east; declare crossesAntimeridian explicitly")) {
            try decode(#"{"schemaVersion":1,\#(f),"extent":{"kind":"bounds","bounds":{"west":170,"south":-20,"east":-170,"north":0,"longitudeMode":"normal"}}}"#)
        }
        #expect(throws: MapError.wire(path: "$.frame", reason: "invalid declaration: frame size must be finite and positive")) {
            try decode(#"{"schemaVersion":1,"frame":{"width":0,"height":100}}"#)
        }
    }
}

@Suite("SC05 resolution")
struct ResolutionTests {
    let resolver = plainResolver(pack: fixturePack)

    func resolve(_ request: MapRequest, _ r: MapResolver? = nil) throws -> ResolvedMap {
        try (r ?? resolver).resolve(try Presets.expand(request))
    }

    @Test func countryOutlineIsolatesTheSubjectAndKeepsItsHoleAndIslands() throws {
        let map = try resolve(MapRequest(preset: PresetRef(id: "S07", version: 1), subject: .features([.admin0(iso3166Alpha3: "ZAF")]), frame: frame()))
        #expect(map.subjectFeatures == [FeatureID("natural-earth/admin0:1159321431")])
        #expect(map.scene.items.count == 1)
        let item = map.scene.items[0]
        #expect(item.area.polygons.count == 2)                       // mainland and the Prince Edward Islands
        #expect(item.area.polygons.contains { $0.count == 2 })       // Lesotho stays a hole
        #expect(map.projection.kind == "orthographic" && map.projection.chosenAutomatically)
        for p in item.area.polygons.flatMap({ $0.flatMap { $0 } }) {
            #expect(p.x >= 20 - 1e-6 && p.x <= 580 + 1e-6 && p.y >= 20 - 1e-6 && p.y <= 380 + 1e-6)
        }
    }

    @Test func aliasesResolveExactlyOrFailTyped() throws {
        let missing = FeatureRef.admin0(iso3166Alpha3: "XXX")
        #expect(throws: MapError.featureNotFound(missing)) {
            try resolve(MapRequest(preset: PresetRef(id: "S07", version: 1), subject: .features([missing]), frame: frame()))
        }
        let byID = FeatureRef(namespace: .featureID, value: "natural-earth/admin0:1159321027")
        let map = try resolve(MapRequest(preset: PresetRef(id: "S07", version: 1), subject: .features([byID]), frame: frame()))
        #expect(map.subjectFeatures == [FeatureID("natural-earth/admin0:1159321027")])
    }

    @Test func locatorHighlightsTheSubjectOnTopOfItsContext() throws {
        let map = try resolve(MapRequest(preset: PresetRef(id: "S09", version: 1), subject: .features([.admin0(iso3166Alpha3: "LSO")]), frame: frame(500, 500)))
        let countries = map.scene.items.filter { $0.layer == "countries" }
        #expect(countries.last?.feature == FeatureID("natural-earth/admin0:1159321027"))
        #expect(countries.last?.isFocus == true)
        #expect(countries.dropLast().allSatisfy { !$0.isFocus })
        #expect(map.scene.items.first?.layer == "decoration:water")
        #expect(map.scene.items.last?.layer == "decoration:sphereOutline")
    }

    @Test func requiredAndOptionalLayersAreDistinguished() throws {
        let bare = plainResolver()
        let required = try LayerSpec(id: "land", source: .catalog(.land), portrayal: .area)
        #expect(throws: MapError.missingCatalog(role: "land")) {
            try resolve(MapRequest(subject: .world, extent: .world, layers: [required], frame: frame()), bare)
        }
        let optional = try LayerSpec(id: "land", source: .catalog(.land), requirement: .optional, portrayal: .area)
        let map = try resolve(MapRequest(subject: .world, extent: .world, layers: [optional], frame: frame()), bare)
        #expect(map.layers == [LayerReceipt(id: "land", source: "catalog:land", selected: 0, drawn: 0, clippedAway: 0, omitted: true, filteredOut: 0, filterUnknown: 0)])
        #expect(map.diagnostics.contains { $0.contains("optional layer omitted") })
    }

    @Test func labelsAndUnadmittedCombinationsAreErrorsNotSilentFallbacks() throws {
        let hemisphere = Extent.hemisphere(center: try GeoCoordinate(longitude: 0, latitude: 0))
        #expect(throws: MapError.invalid("a hemisphere extent needs an azimuthal projection (orthographic, azimuthalEqualArea or azimuthalEquidistant)")) {
            try resolve(MapRequest(subject: .world, extent: hemisphere, projection: .equalEarth(centralMeridian: 0), layers: [], frame: frame()))
        }
        let places = try LayerSpec(id: "p", source: .catalog(.populatedPlaces), portrayal: .area)
        #expect(throws: MapError.self) { try resolve(MapRequest(subject: .world, extent: .world, layers: [places], frame: frame())) }
    }

    @Test func politicalClassesComeFromMapColor7() throws {
        let map = try resolve(MapRequest(preset: PresetRef(id: "S02", version: 1), frame: frame()))
        let theme = ThemeDefinition.politicalAtlas
        for item in map.scene.items where item.layer == "countries" {
            let feature = try #require(try fixturePack.feature(item.feature!))
            let c = try #require(feature.properties["cartography.paletteClass.MAPCOLOR7"]?.integerValue)
            #expect(item.style.fill == theme.politicalClasses[Int(c) - 1])
        }
    }

    /// Russia and Fiji are cut along ±180° in the source. Wherever the map's seam lies,
    /// those cut edges must never be stroked; the fill may still touch them.
    @Test(arguments: [0.0, 150.0, -170.0])
    func sourceCutsAreNeverStroked(centralMeridian: Double) throws {
        let countries = try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area)
        let map = try resolve(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: centralMeridian),
                                         layers: [countries], frame: frame(960, 500)))
        let p = map.projection
        let projection = Projection(.equalEarth).rotated(p.rotation[0], p.rotation[1], p.rotation[2]).scaled(p.scale).translated(x: p.translate[0], y: p.translate[1])
        func onAntimeridian(_ q: PlanarPoint) -> Bool {
            guard let (lon, _) = projection.invert(q) else { return false }
            return abs(abs(lon) - 180) < 1e-7
        }
        var cutSegments = 0
        for item in map.scene.items {
            for line in item.outline.lines {
                for (a, b) in zip(line, line.dropFirst()) where onAntimeridian(a) && onAntimeridian(b) && hypot(a.x - b.x, a.y - b.y) > 1e-3 {
                    cutSegments += 1
                }
            }
        }
        #expect(cutSegments == 0)
        // The source really has such edges: the test would see them if they were stroked.
        let russia = try #require(try fixturePack.feature(FeatureID("natural-earth/admin0:1159321201")))
        guard case .place(let place) = russia.geometry else { Issue.record("not a place"); return }
        let sourceCuts = place.polygons.flatMap(\.rings).reduce(0) { n, ring in
            n + zip(ring.vertices, ring.vertices.dropFirst()).filter { MapResolver.isSourceCut($0, $1) }.count
        }
        #expect(sourceCuts > 0)
    }

    @Test func greatCircleRouteAcrossTheSeamSplitsIntoTwoLines() throws {
        let route = try GeoPath([try GeoCoordinate(longitude: 151.209, latitude: -33.868), try GeoCoordinate(longitude: -70.669, latitude: -33.449)], edges: .greatCircle)
        let stop = GeoGeometry.point(GeoPoint(try GeoCoordinate(longitude: 151.209, latitude: -33.868)))
        let resolver = plainResolver(inputs: ["route": [AuthorFeature(id: "syd-scl", geometry: .path(route))],
                                            "stops": [AuthorFeature(id: "syd", geometry: stop)]])
        let layers = [try LayerSpec(id: "route", source: .input("route"), portrayal: .line),
                      try LayerSpec(id: "stops", source: .input("stops"), portrayal: .point)]
        let atZero = try resolve(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: 0), layers: layers, frame: frame(960, 500)), resolver)
        #expect(atZero.scene.items.first { $0.layer == "route" }?.outline.lines.count == 2)
        let pacific = try resolve(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: 180), layers: layers, frame: frame(960, 500)), resolver)
        #expect(pacific.scene.items.first { $0.layer == "route" }?.outline.lines.count == 1)
        #expect(pacific.scene.items.first { $0.layer == "stops" }?.feature == FeatureID("input/stops:syd"))
        // No catalog bound at all: author geography alone is a valid map.
        #expect(pacific.catalogID == nil)
    }

    @Test func selfIntersectingAuthorAreaIsRejected() throws {
        let bowtie = try GeoRing.closing([(0.0, 0.0), (4, 0), (0, 2), (2, 4)].map { try GeoCoordinate(longitude: $0.0, latitude: $0.1) },
                                         edges: .coordinateLinear)
        let resolver = plainResolver(inputs: ["areas": [AuthorFeature(id: "bad", geometry: .place(Place(try GeoPolygon(shell: bowtie))))]])
        let layers = [try LayerSpec(id: "areas", source: .input("areas"), portrayal: .area)]
        do {
            _ = try resolve(MapRequest(subject: .world, extent: .world, layers: layers, frame: frame(600, 400)), resolver)
            Issue.record("bowtie drawn")
        } catch {
            #expect("\(error)".contains("input areas feature bad"))
            #expect("\(error)".contains("intersects itself"))
        }
    }

    @Test func windowsClipToTheFrameAndOmitTheSphereOutline() throws {
        let bounds = try BoundsSpec(west: 170, south: -25, east: -170, north: -10, longitudeMode: .crossesAntimeridian)
        let countries = try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area)
        let map = try resolve(MapRequest(subject: .bounds(bounds), extent: .bounds(bounds), layers: [countries], frame: frame(600, 400, padding: 0),
                                         decorations: [.water, .sphereOutline]))
        #expect(map.projection.clipExtent == [0, 0, 600, 400])
        #expect(map.diagnostics.contains { $0.hasPrefix("sphereOutline omitted") })
        let fiji = try #require(map.scene.items.first { $0.feature == FeatureID("natural-earth/admin0:1159320625") })
        #expect(!fiji.area.polygons.isEmpty)
        for q in map.scene.items.flatMap({ $0.area.polygons.flatMap { $0.flatMap { $0 } } + $0.outline.lines.flatMap { $0 } }) {
            #expect(q.x >= -1e-6 && q.x <= 600 + 1e-6 && q.y >= -1e-6 && q.y <= 400 + 1e-6)
        }
    }
}

@Suite("SC05 SVG")
struct SVGTests {
    @Test func renderingIsDeterministicAndWellFormed() throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example("country-locator-zaf")))
        let a = SVGRenderer().render(try plainResolver(pack: fixturePack).resolve(spec))
        let b = SVGRenderer().render(try plainResolver(pack: fixturePack).resolve(spec))
        #expect(a == b)
        #expect(a.hasPrefix("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"520pt\" height=\"520pt\" viewBox=\"0 0 520 520\">"))
        #expect(!a.contains("nan") && !a.contains("inf"))
        #expect(a.contains("data-focus=\"true\""))
        #expect(a.contains("<desc>natural-earth-v5.1.2-fixture-50m-r2. Made with Natural Earth.</desc>"))
        // Balanced groups, and every path has data.
        #expect(a.components(separatedBy: "<g ").count == a.components(separatedBy: "</g>").count)
        #expect(!a.contains("d=\"\""))
    }

    /// Golden files rendered from the fixture pack. Numbers are compared with a
    /// tolerance of 0.011 output units, because the last printed digit may differ
    /// between platform math libraries; structure must match exactly.
    @Test(arguments: ["SC05/country-outline-zaf", "SC05/country-locator-zaf", "SC05/point-path-route",
                      "SC05b/southern-africa-de", "SC05b/russia-ar", "SC05b/world-peaks", "SC05b/labelled-route",
                      "SC06b/southern-africa-locator", "SC06b/antarctica-polar",
                      "SC09/twin-hemispheres", "SC09/south-africa-gazetteer"])
    func matchesGolden(path: String) throws {
        let wave = String(path.split(separator: "/")[0]), name = String(path.split(separator: "/")[1])
        var inputs: [String: [AuthorFeature]] = [:]
        let inputURL = repository.appendingPathComponent("Examples/MapDeclarations/\(wave)/\(name).inputs.json")
        if FileManager.default.fileExists(atPath: inputURL.path) { inputs = try MapWire.decodeInputs([UInt8](try Data(contentsOf: inputURL))) }
        let spec = try Presets.expand(try MapWire.decodeRequest(try example(name, wave: wave)))
        let svg = SVGRenderer().render(try plainResolver(pack: fixturePack, inputs: inputs).resolve(spec))
        let url = Bundle.module.url(forResource: "Fixtures/\(name).fixture", withExtension: "svg")!
        let golden = try String(contentsOf: url, encoding: .utf8)
        let (a, na) = tokens(svg), (b, nb) = tokens(golden)
        #expect(a == b, "structure differs from \(name).fixture.svg")
        #expect(na.count == nb.count)
        let worst = zip(na, nb).map { abs($0 - $1) }.max() ?? 0
        #expect(worst <= 0.011, "largest numeric difference \(worst)")
    }

    func tokens(_ s: String) -> (String, [Double]) {
        var text = "", numbers: [Double] = [], current = ""
        func flush() {
            if let v = Double(current), current != "-" { numbers.append(v); text += "#" } else { text += current }
            current = ""
        }
        for c in s {
            if c.isNumber || c == "." || (c == "-" && current.isEmpty) { current.append(c) } else { flush(); text.append(c) }
        }
        flush()
        return (text, numbers)
    }
}
