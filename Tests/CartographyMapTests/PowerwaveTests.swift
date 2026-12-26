// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO
@testable import CartographyMap
import CartographyNaturalEarth
import CartographyProjection
import Foundation
import Testing

@Suite("SC09 legend, hemispheres and filter presets")
struct PowerwaveTests {
    let resolver = plainResolver(pack: fixturePack)

    func resolveExample(_ name: String) throws -> ResolvedMap {
        try resolver.resolve(try Presets.expand(try MapWire.decodeRequest(try example(name, wave: "SC09"))))
    }

    @Test(arguments: ["world-capitals", "south-africa-gazetteer", "twin-hemispheres", "africa-hemisphere", "world-cities-region", "africa-boundaries"])
    func examplesResolveAndCanonicalizeStably(name: String) throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example(name, wave: "SC09")))
        let canonical = try MapWire.canonical(spec)
        #expect(try MapWire.canonical(Presets.expand(MapWire.decodeRequest(Array(canonical.utf8)))) == canonical)
        let svg = SVGRenderer().render(try resolver.resolve(spec))
        #expect(!svg.contains("nan") && !svg.contains("inf"))
    }

    @Test func legendListsDrawnLayersAndKeepsLabelsClear() throws {
        let map = try resolveExample("world-capitals")
        let legend = map.scene.labels.filter { $0.layer == "legend" }
        // Land is hidden by the preset; countries and the capitals are listed under their legend texts.
        #expect(legend.map(\.text) == ["Countries", "National capital"])
        let panel = try #require(map.scene.items.first { $0.layer == "decoration:legend" })
        let xs = panel.area.polygons[0][0].map(\.x), ys = panel.area.polygons[0][0].map(\.y)
        let box = PlanarRect(x0: xs.min()!, y0: ys.min()!, x1: xs.max()!, y1: ys.max()!)
        #expect(box.x0 == 10 && box.y1 == 470)
        for label in map.scene.labels where label.layer != "legend" {
            #expect(!(label.box.x0 < box.x1 && box.x0 < label.box.x1 && label.box.y0 < box.y1 && box.y0 < label.box.y1))
        }
        // One swatch per entry, drawn with the layer's style, above every map item.
        let swatches = map.scene.items.filter { $0.layer == "decoration:legend" }
        #expect(swatches.count == 3)
        #expect(map.scene.items.suffix(3).allSatisfy { $0.layer == "decoration:legend" })
        #expect(swatches.last?.points.count == 1)
    }

    @Test func legendRulesAreChecked() throws {
        var request = MapRequest(preset: PresetRef(id: "S09", version: 1), subject: .features([.admin0(iso3166Alpha3: "ZAF")]),
                                 extent: .bounds(try BoundsSpec(west: 10, south: -40, east: 40, north: -20)), frame: frame())
        request.decorations = [.locatorInset(corner: .bottomRight, diameter: 100, margin: 10), .legend(corner: .bottomRight, title: nil)]
        #expect(throws: MapError.invalid("the legend and a locator inset share the bottomRight corner")) {
            try resolver.resolve(try Presets.expand(request))
        }
        request.decorations = [.legend(corner: .topLeft, title: nil)]
        request.layers = [try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area, legend: .hidden)]
        let map = try resolver.resolve(try Presets.expand(request))
        #expect(map.diagnostics.contains("legend omitted: no drawn layer is listed"))
        #expect(throws: MapError.invalid("layer a: legend label must not be empty")) {
            try LayerSpec(id: "a", source: .catalog(.land), portrayal: .area, legend: .label(" "))
        }
    }

    @Test func gazetteerSelectsTheCountrysPlacesAndKeepsThemAboveTheFocus() throws {
        let map = try resolveExample("south-africa-gazetteer")
        #expect(map.layers.map(\.id) == ["countries", "places"])
        #expect(map.layers[1].selected == 13)
        #expect(map.layers[1].filteredOut == 124)
        // The highlighted country is last among the countries but below the places.
        let layers = map.scene.items.map(\.layer)
        let focus = try #require(map.scene.items.lastIndex { $0.isFocus })
        #expect(layers[focus] == "countries")
        #expect(layers[(focus + 1)...].allSatisfy { $0 != "countries" })
        #expect(layers.firstIndex(of: "places")! > focus)
    }

    @Test func twinHemispheresPlaceTwoPanesSideBySide() throws {
        let map = try resolveExample("twin-hemispheres")
        #expect(map.panes.count == 2)
        #expect(map.panes.map(\.kind) == ["azimuthalEqualArea", "azimuthalEqualArea"])
        let automatic = map.panes.allSatisfy { $0.chosenAutomatically }
        #expect(automatic)
        #expect(map.panes[0].rotation[0] == 110 && map.panes[1].rotation[0] == -70)
        #expect(map.panes[1].translate[0] - map.panes[0].translate[0] == 480)
        // Each pane has its own water disc; every drawn point stays inside the frame.
        #expect(map.scene.items.filter { $0.layer == "decoration:water" }.count == 2)
        for item in map.scene.items {
            for p in item.area.polygons.flatMap({ $0.flatMap { $0 } }) + item.points {
                #expect(p.x >= -1e-6 && p.x <= 960 + 1e-6)
            }
        }
        // A country on both hemispheres is drawn twice but counted once, and named once.
        let russia = map.scene.items.filter { $0.layer == "countries" && $0.feature == FeatureID("natural-earth/admin0:1159321201") }
        #expect(russia.count == 2)
        #expect(map.layers[0].drawn == map.layers[0].selected)
        let named = map.scene.labels.compactMap(\.feature)
        #expect(named.count == Set(named).count)
        // Every capital lies on one of the two hemispheres.
        #expect(map.layers[2].drawn == 7)
    }

    @Test func twinHemispheresNeedAnAutomaticProjection() throws {
        var request = MapRequest(preset: PresetRef(id: "S19", version: 1), extent: .twinHemispheres(dividingMeridian: -20), frame: frame(800, 400))
        request.projection = .equalEarth(centralMeridian: 0)
        #expect(throws: MapError.invalid("twin hemispheres take projection automatic: goal equalArea gives Lambert azimuthal equal-area, reference and globe give orthographic")) { () throws -> Void in
            try resolver.resolve(try Presets.expand(request))
        }
        request.projection = nil
        let map = try resolver.resolve(try Presets.expand(request))
        #expect(map.panes.map(\.kind) == ["orthographic", "orthographic"])
        #expect(throws: MapError.invalid("preset S19 needs a hemisphere or twinHemispheres extent")) {
            try Presets.expand(MapRequest(preset: PresetRef(id: "S19", version: 1), extent: .world, frame: frame()))
        }
    }

    func receipt(_ layer: LayerSpec) throws -> LayerReceipt {
        try resolver.resolve(try Presets.expand(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: 0),
                                                           layers: [layer], frame: frame()))).layers[0]
    }

    @Test func regionFilterGroupsCountriesAndTheirPlaces() throws {
        // Fixture countries: South Africa and Lesotho (Africa), Russia, Fiji, Antarctica.
        let africa = LayerFilter.region(.continent, ["africa"])
        #expect(try receipt(try LayerSpec(id: "c", source: .catalog(.countries), portrayal: .area, filter: africa)).selected == 2)
        #expect(try receipt(try LayerSpec(id: "p", source: .catalog(.populatedPlaces), portrayal: .point, filter: africa)).selected == 14)
        let layer = try LayerSpec(id: "p", source: .catalog(.populatedPlaces), portrayal: .point, filter: .region(.unSubregion, ["Southern africa"]))
        #expect(layer.filter == .region(.unSubregion, ["Southern Africa"]))
        #expect(throws: MapError.invalid("layer a: filter region applies to countries and populatedPlaces")) {
            try LayerSpec(id: "a", source: .catalog(.airports), portrayal: .point, filter: .region(.continent, ["Africa"]))
        }
        #expect(throws: MapError.self) {
            try LayerSpec(id: "a", source: .catalog(.countries), portrayal: .area, filter: .region(.continent, ["Atlantis"]))
        }
    }

    @Test func boundaryLayersDrawAsLinesAndDisputedOnesDashed() throws {
        let land = try receipt(try LayerSpec(id: "b", source: .catalog(.boundaries), portrayal: .line))
        #expect(land.selected > 0 && land.drawn == land.selected)
        let international = try receipt(try LayerSpec(id: "b", source: .catalog(.boundaries), portrayal: .line,
                                                      filter: .featureClass(["International boundary (verify)"])))
        #expect(international.selected + international.filteredOut == land.selected)
        let spec = try Presets.expand(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: 0),
                                                 layers: [try LayerSpec(id: "d", source: .catalog(.disputedBoundaries), portrayal: .line)], frame: frame()))
        let svg = SVGRenderer().render(try resolver.resolve(spec))
        #expect(svg.contains("stroke-dasharray=\"2.5 2\""))
        #expect(throws: MapError.invalid("layer b: area portrayal needs areal geometry (natural-earth/admin0-boundary-lines:1746706295)")) { () throws -> Void in
            _ = try receipt(try LayerSpec(id: "b", source: .catalog(.boundaries), portrayal: .area))
        }
    }
}
