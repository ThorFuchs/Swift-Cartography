// SPDX-License-Identifier: Apache-2.0
import CartographyCore
@testable import CartographyMap
import CartographyNaturalEarth
import CartographyProjection
import Foundation
import Testing

@Suite("Refined finish")
struct RefinedTests {
    static let pack = fixturePack

    static func resolve(_ json: String, _ finish: MapFinish = .refined, _ colors: MapColors? = nil, inputs: String? = nil) throws -> ResolvedMap {
        let bound = try inputs.map { try MapWire.decodeInputs(Array($0.utf8)) } ?? [:]
        var resolver = MapResolver(pack: pack, inputs: bound)
        (resolver.finish, resolver.colors) = (finish, colors)
        return try resolver.resolve(try Presets.expand(try MapWire.decodeRequest(Array(json.utf8))))
    }

    static let window = #""extent": {"kind": "bounds", "bounds": {"west": 10, "south": -36, "east": 40, "north": -15, "longitudeMode": "normal"}}, "frame": {"width": 640, "height": 440, "unit": "pt", "padding": 8}"#
    static let countries = #""layers": [{"id": "countries", "source": {"kind": "catalog", "role": "countries"}, "portrayal": "area"}]"#

    static let atlas = #"{"schemaVersion": 1, "subject": {"kind": "world"}, \#(window), "layers": [{"id": "countries", "source": {"kind": "catalog", "role": "countries"}, "portrayal": "area", "labels": {"mode": "on"}}], "labels": {"mode": "on"}, "decorations": [{"kind": "water"}]}"#

    static func symbols(_ values: [Double]) -> String {
        let rows = values.enumerated().map { #"{"lon": \#(14 + 5 * $0), "lat": -25, "value": \#($1), "label": "Site \#($0)"}"# }.joined(separator: ",")
        return #"{"schemaVersion": 1, "subject": {"kind": "world"}, \#(window), \#(countries), "labels": {"mode": "on"}, "decorations": [{"kind": "water"}], "data": {"type": "proportionalSymbols", "rows": [\#(rows)], "legend": {"title": "Guests", "unit": "thousand"}}}"#
    }

    @Test func theFinishCanBeChosen() throws {
        let json = Self.symbols([10, 20, 5])
        let svg = SVGRenderer().render(try Self.resolve(json, .plain))
        #expect(MapResolver().finish == .refined)
        #expect(svg.contains("Fira Sans") && !svg.contains("clipPath") && !svg.contains("Inter"))
    }

    /// Names are larger than in the plain finish, and South Africa surrounds Lesotho.
    @Test func theHighlightedAreaKeepsItsNameOnASmallMap() throws {
        let bounds = try BoundsSpec(west: 14, south: -35.5, east: 34, north: -21)
        let layer = try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area)
        let map = try MapResolver(pack: fixturePack).resolve(try Presets.expand(MapRequest(
            subject: .features([.admin0(iso3166Alpha3: "LSO")]), extent: .bounds(bounds), focus: .highlight, layers: [layer],
            frame: try MapFrame(width: 260, height: 220, unit: .pt, padding: 0), labels: try .on())))
        #expect(map.scene.labels.contains { $0.text == "Lesotho" })
    }

    @Test func dataStandsOnNeutralGround() throws {
        let map = try Self.resolve(Self.symbols([10, 20, 5]))
        let water = try #require(map.scene.items.first { $0.layer == "decoration:water" })
        let land = try #require(map.scene.items.first { $0.layer == "countries" })
        #expect(water.style.fill == .rgb(0xFF, 0xFF, 0xFF))
        #expect(land.style.fill.contrast(with: .rgb(0xFF, 0xFF, 0xFF)) < 1.3 && !land.style.fill.isBlue)
        #expect(map.scene.items.contains { $0.layer == DataLayer.layerID && $0.style.fill.isBlue })
    }

    @Test(arguments: [MapColors.refined, .refinedDark, MapColors(background: .rgb(0xFB, 0xF3, 0xE4), ink: .rgb(0x40, 0x20, 0x10), accent: .rgb(0xB0, 0x40, 0x20))])
    func namesAreReadable(_ colors: MapColors) throws {
        let paper = try #require(colors.background)
        for data in [true, false] {
            let map = try Self.resolve(data ? Self.symbols([10, 20, 5]) : Self.atlas, .refined, colors)
            #expect(!map.scene.labels.isEmpty)
            #expect(map.scene.labels.allSatisfy { $0.fill.contrast(with: paper) >= 4.5 && $0.family == "Inter" })
        }
    }

    @Test func aSmallValueStaysVisible() throws {
        let map = try Self.resolve(Self.symbols([1, 5000, 0]))
        let radii = map.scene.items.filter { $0.layer == DataLayer.layerID && !$0.points.isEmpty }.map(\.style.markerSize)
        #expect(radii.count == 2, "zero has no circle")
        #expect((radii.min() ?? 0) >= 2)
    }

    @Test func theMapHasRoundCornersAndTheLegendNoFrame() throws {
        let map = try Self.resolve(Self.symbols([10, 20, 5]))
        #expect(map.scene.cornerRadius == 12)
        let svg = SVGRenderer(idPrefix: "a-").render(map)
        #expect(svg.contains(#"<clipPath id="a-frame">"#) && svg.contains(##"clip-path="url(#a-frame)""##))
        let panel = try #require(map.scene.items.first { $0.layer == "decoration:dataLegend" })
        #expect(panel.style.stroke == .none && panel.area.polygons[0][0].count > 4)
        #expect(map.scene.labels.contains { $0.text == "thousand" } && map.scene.labels.contains { $0.text == "Guests" })
    }

    @Test func aNameKeepsOffTheRouteWhereItCan() throws {
        let json = #"{"schemaVersion": 1, "subject": {"kind": "world"}, \#(Self.window), "labels": {"mode": "on"}, "layers": [{"id": "way", "source": {"kind": "input", "id": "way"}, "portrayal": "line"}, {"id": "stop", "source": {"kind": "input", "id": "stop"}, "portrayal": "point"}]}"#
        let inputs = #"{"way": [{"id": "w", "geometry": {"type": "path", "edge": "greatCircle", "coordinates": [[20, -25], [35, -25]]}}], "stop": [{"id": "s", "geometry": {"type": "point", "coordinate": [20, -25]}, "label": "Harbour"}]}"#
        #expect(try Self.resolve(json, .plain, inputs: inputs).scene.labels.first?.position == "E")
        let map = try Self.resolve(json, inputs: inputs)
        #expect(map.scene.labels.count == 1 && map.scene.labels.first?.position == "W")
        #expect(map.scene.items.filter { $0.layer == "way" }.count == 2, "the route has an edge in the colour of the page")
    }

    @Test func noPoliticalClassHasTheColourOfTheWater() {
        for colors in [MapColors.refined, .refinedDark] {
            let theme = ThemeDefinition.politicalAtlas.refined(by: colors, data: nil)
            #expect(Set(theme.politicalClasses.map(\.description)).count == 7)
            #expect(theme.politicalClasses.allSatisfy { OKLab.hueDistance($0, theme.water) > 0.02 })
        }
    }
}
