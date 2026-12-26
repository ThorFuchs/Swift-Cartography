// SPDX-License-Identifier: Apache-2.0
import CartographyCore
@testable import CartographyMap
import CartographyNaturalEarth
@testable import CartographyProjection
import Foundation
import Testing

@Suite("SC06 projections and locator insets")
struct ProjectionInsetTests {
    @Test(arguments: ["world-natural-earth", "europe-albers", "arctic-polar", "antarctica-polar", "japan-locator", "southern-africa-locator",
                      "south-america-hemisphere"])
    func examplesDecodeExpandAndCanonicalizeStably(name: String) throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example(name, wave: "SC06b")))
        let canonical = try MapWire.canonical(spec)
        #expect(try MapWire.canonical(Presets.expand(try MapWire.decodeRequest(Array(canonical.utf8)))) == canonical)
    }

    func bounds(_ w: Double, _ s: Double, _ e: Double, _ n: Double, _ mode: BoundsSpec.LongitudeMode = .normal) -> BoundsSpec {
        try! BoundsSpec(west: w, south: s, east: e, north: n, longitudeMode: mode)
    }

    func resolveEqualArea(_ b: BoundsSpec?, frame f: MapFrame = frame(), decorations: [Decoration] = []) throws -> ResolvedMap {
        let request = MapRequest(subject: b.map { .bounds($0) } ?? .world, extent: b.map { .bounds($0) } ?? .world,
                                 projection: .automatic(goal: .equalArea), layers: [], frame: f, decorations: decorations)
        return try plainResolver(pack: fixturePack).resolve(try Presets.expand(request))
    }

    @Test func equalAreaGoalChoosesByExtent() throws {
        #expect(try resolveEqualArea(nil).projection.kind == "equalEarth")
        // Mid-latitudes, wider than tall: Albers on the view's central meridian.
        let europe = try resolveEqualArea(bounds(-12, 34, 35, 61)).projection
        #expect(europe.kind == "albers" && europe.chosenAutomatically && europe.rotation[0] == -11.5)
        // Beyond 85°: azimuthal on the pole.
        let arctic = try resolveEqualArea(bounds(-180, 55, 180, 90, .allLongitudes)).projection
        #expect(arctic.kind == "azimuthalEqualArea" && arctic.rotation[1] == -90 && arctic.clipAngle == 170)
        let antarctic = try resolveEqualArea(bounds(-180, -90, 180, -60, .allLongitudes)).projection
        #expect(antarctic.kind == "azimuthalEqualArea" && antarctic.rotation[1] == 90)
        // Tropics and tall views: azimuthal on the view's centre.
        let tropics = try resolveEqualArea(bounds(95, -11, 141, 6)).projection
        #expect(tropics.kind == "azimuthalEqualArea" && abs(tropics.rotation[1] - 2.5) < 1e-9)
        #expect(try resolveEqualArea(bounds(-80, -56, -34, 13)).projection.kind == "azimuthalEqualArea")
        // Wider than 200°: Equal Earth on the view.
        #expect(try resolveEqualArea(bounds(-170, 20, 60, 60)).projection.kind == "equalEarth")
        // A view straddling the Equator is never conic.
        #expect(try resolveEqualArea(bounds(-30, -20, 60, 25)).projection.kind == "azimuthalEqualArea")
    }

    @Test func conicParallelsDefaultToOneSixthInsideTheView() throws {
        let spec = try Presets.expand(MapRequest(subject: .bounds(bounds(-12, 34, 35, 61)), extent: .bounds(bounds(-12, 34, 35, 61)),
                                                 projection: .albers(standardParallels: nil, centralMeridian: nil), layers: [], frame: frame()))
        let (p, kind, automatic) = try plainResolver().chooseProjection(spec, subject: nil)
        #expect(kind == "albers" && !automatic)
        let raw = try #require(p.raw as? ConicEqualAreaRaw)
        let expected = try #require(ConicEqualAreaRaw(38.5 * .pi / 180, 56.5 * .pi / 180))
        #expect(abs(raw.n - expected.n) < 1e-12 && abs(raw.c - expected.c) < 1e-12)
        // Symmetric parallels fall back to cylindrical equal-area.
        let symmetric = Projection.conicEqualArea(parallels: (-20, 20))
        #expect(symmetric.raw is CylindricalEqualAreaRaw)
    }

    @Test func projectionRulesAreEnforced() throws {
        #expect(throws: MapError.invalid("a conic projection cannot show the whole world; use a regional extent")) {
            try plainResolver().resolve(try Presets.expand(MapRequest(subject: .world, extent: .world,
                                                                    projection: .albers(standardParallels: [20, 50], centralMeridian: 0),
                                                                    layers: [], frame: frame())))
        }
        #expect(throws: MapError.self) {
            try plainResolver().resolve(try Presets.expand(MapRequest(subject: .world, extent: .hemisphere(center: try GeoCoordinate(longitude: 0, latitude: 0)),
                                                                    projection: .naturalEarth1(centralMeridian: 0), layers: [], frame: frame())))
        }
        let hemisphere = try plainResolver().resolve(try Presets.expand(MapRequest(
            subject: .world, extent: .hemisphere(center: try GeoCoordinate(longitude: -60, latitude: -15)),
            projection: .azimuthalEqualArea(center: try GeoCoordinate(longitude: -60, latitude: -15)), layers: [], frame: frame(400, 400))))
        #expect(hemisphere.projection.clipAngle == 90)
        #expect(throws: MapError.wire(path: "$.projection.standardParallels", reason: "expected two standard parallels")) {
            try MapWire.decodeRequest(Array(#"{"schemaVersion": 1, "frame": {"width": 10, "height": 10}, "projection": {"kind": "albers", "standardParallels": [30]}}"#.utf8))
        }
        #expect(throws: MapError.self) {
            try MapWire.decodeRequest(Array(#"{"schemaVersion": 1, "frame": {"width": 10, "height": 10}, "decorations": [{"kind": "locatorInset", "corner": "middle"}]}"#.utf8))
        }
    }

    @Test func antarcticaIsNotInvertedOnANorthPolarMap() throws {
        let countries = try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area)
        let request = MapRequest(subject: .bounds(bounds(-180, 55, 180, 90, .allLongitudes)),
                                 extent: .bounds(bounds(-180, 55, 180, 90, .allLongitudes)),
                                 projection: .automatic(goal: .equalArea), layers: [countries], frame: frame(500, 500, padding: 0))
        let map = try plainResolver(pack: fixturePack).resolve(try Presets.expand(request))
        let centre = PlanarPoint(x: 250, y: 250)
        // Only Russia of the fixture countries reaches the view; nothing covers the pole.
        #expect(map.scene.items.filter { $0.kind == .area }.compactMap(\.feature).allSatisfy { !$0.rawValue.isEmpty })
        for item in map.scene.items where item.kind == .area {
            #expect(item.area.polygonBounds(containing: centre) == nil, "\(item.feature?.rawValue ?? "?") covers the pole")
        }
        #expect(map.layers[0].drawn >= 1)
    }

    @Test func locatorInsetDrawsAGlobeInTheCornerAndKeepsLabelsAway() throws {
        var request = MapRequest(preset: PresetRef(id: "S11", version: 1),
                                 subject: .features([FeatureRef(namespace: .iso3166Alpha3, value: "ZAF")]), extent: .fitSubject,
                                 projection: .automatic(goal: .equalArea),
                                 layers: [try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area)], frame: frame(600, 500, padding: 10),
                                 labels: try .on())
        request.decorations = [.water, .locatorInset(corner: .topLeft, diameter: 100, margin: 10)]
        let map = try plainResolver(pack: fixturePack).resolve(try Presets.expand(request))
        let inset = map.scene.items.filter { $0.layer.hasPrefix("inset:locator:") }
        #expect(inset.map(\.layer) == ["inset:locator:halo", "inset:locator:water", "inset:locator:land",
                                       "inset:locator:extent", "inset:locator:outline"])
        #expect(map.scene.items.suffix(5).map(\.layer) == inset.map(\.layer), "the inset is drawn above the map")
        let disc = PlanarRect(x0: 10, y0: 10, x1: 110, y1: 110)
        for item in inset {
            let pts = item.area.polygons.flatMap { $0.flatMap { $0 } } + item.outline.lines.flatMap { $0 } + item.points
            #expect(!pts.isEmpty, "\(item.layer)")
            #expect(pts.allSatisfy { $0.x >= disc.x0 - 1e-6 && $0.x <= disc.x1 + 1e-6 && $0.y >= disc.y0 - 1e-6 && $0.y <= disc.y1 + 1e-6 })
        }
        // South Africa sits near the globe's centre: the inset is centred on the view.
        let extent = try #require(inset.first { $0.layer == "inset:locator:extent" })
        let ex = extent.outline.lines.flatMap { $0 }.map(\.x), ey = extent.outline.lines.flatMap { $0 }.map(\.y)
        #expect(abs((ex.min()! + ex.max()!) / 2 - 60) < 3 && abs((ey.min()! + ey.max()!) / 2 - 60) < 3)
        let guarded = disc.inflated(by: 2)
        #expect(map.scene.labels.allSatisfy { $0.box.x1 <= guarded.x0 || $0.box.x0 >= guarded.x1 || $0.box.y1 <= guarded.y0 || $0.box.y0 >= guarded.y1 })
        #expect(!map.scene.labels.isEmpty)
        let svg = SVGRenderer().render(map.scene)
        #expect(svg.contains("data-layer=\"inset:locator:extent\""))
    }

    @Test func locatorInsetNeedsARegionalViewThatFits() throws {
        #expect(throws: MapError.invalid("a locator inset needs a regional view (bounds or fitSubject extent)")) {
            try resolveEqualArea(nil, decorations: [.locatorInset(corner: .bottomRight, diameter: 100, margin: 10)])
        }
        #expect(throws: MapError.self) {
            try resolveEqualArea(bounds(0, 40, 20, 50), decorations: [.locatorInset(corner: .bottomRight, diameter: 300, margin: 10)])
        }
        // A view too small to outline at inset size is marked by a point.
        let tiny = try resolveEqualArea(bounds(7, 46, 7.2, 46.1), decorations: [.locatorInset(corner: .bottomLeft, diameter: 80, margin: 4)])
        let mark = try #require(tiny.scene.items.first { $0.layer == "inset:locator:extent" })
        #expect(mark.kind == .point && mark.points.count == 1)
    }
}
