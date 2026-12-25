// SPDX-License-Identifier: Apache-2.0
@testable import CartographyMap
import DiagramKit
import Foundation
import MapDiagrams
import Testing

/// `DiagramRequest.style`: the document's colours in place of those of the map's theme.
@Suite("Document style")
struct DocumentStyleTests {
    static let light = DiagramStyle(
        ink: DiagramColor(hex: "#3B0A45"), background: DiagramColor(hex: "#FFF4D6"), lineColor: DiagramColor(hex: "#A0522D"),
        accent: DiagramColor(hex: "#C2185B"), palette: ["#C2185B", "#00796B"].compactMap { DiagramColor(hex: $0) })
    static let dark = DiagramStyle(
        ink: DiagramColor(hex: "#F5F5F7"), background: DiagramColor(hex: "#1C1C1E"), accent: DiagramColor(hex: "#0091FF"),
        palette: ["#0091FF", "#30D158", "#FF9230"].compactMap { DiagramColor(hex: $0) })
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Examples/MapDiagrams")

    func map(_ source: String, _ style: DiagramStyle?) throws -> ResolvedMap {
        try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: source, style: style))
    }

    /// Every colour of a scene, as `#rrggbb`.
    func paints(_ map: ResolvedMap) -> Set<String> {
        Set((map.scene.items.flatMap { [$0.style.fill, $0.style.stroke] } + map.scene.labels.flatMap { [$0.fill, $0.halo] })
            .filter { $0 != .none }.map(\.description))
    }

    /// No example keeps a colour of its theme, and names can be read.
    @Test(arguments: ["world-political", "country-locator", "physical-alps", "route-with-stops", "data-choropleth", "data-bivariate-choropleth",
                      "data-grid-contours", "data-density-contours", "data-bounding-boxes", "data-distance-rings", "data-valued-route"])
    func noColourOfTheThemeIsLeft(_ name: String) throws {
        let source = try String(contentsOf: Self.folder.appendingPathComponent("\(name).map.json"), encoding: .utf8)
        let plain = paints(try map(source, nil))
        for style in [Self.light, Self.dark] {
            let drawn = try map(source, style)
            #expect(paints(drawn).isDisjoint(with: plain), "\(paints(drawn).intersection(plain))")
            #expect(drawn.scene.items.first?.layer == "decoration:page")
            for label in drawn.scene.labels where label.halo != .none { #expect(label.fill.contrast(with: label.halo) >= 4.5, "\(label.text)") }
        }
    }

    /// The first class has a pattern, the second a gradient and the third, whose pattern nobody knows, its plain colour.
    @Test func fillsReachTheClassesOfAPoliticalMap() throws {
        var style = Self.dark
        style.fills = [.pattern(DiagramPattern("stripes.diagonal", size: 12)), .gradient(DiagramGradient(angle: 0, colors: style.palette)), .pattern(DiagramPattern("no.such"))]
        let source = try String(contentsOf: Self.folder.appendingPathComponent("world-political.map.json"), encoding: .utf8)
        let drawn = try map(source, style), patterns = Set(drawn.scene.items.compactMap(\.style.pattern))
        #expect(patterns.count == 2)
        for case .tile(let tile) in patterns { #expect(tile.width == 12 && !tile.shapes.isEmpty && tile.background != .none) }
        let svg = try MapDiagramEngine.svg(for: DiagramRequest(language: .map, source: source, idPrefix: "a-", style: style))
        #expect(svg.contains("<pattern id=\"a-fill") && svg.contains("<linearGradient id=\"a-fill"))
    }

    /// The colour of a choropleth stands for a number.
    @Test func dataMapsStayPlain() throws {
        var style = Self.light
        let source = try String(contentsOf: Self.folder.appendingPathComponent("data-choropleth.map.json"), encoding: .utf8)
        let plain = try map(source, style).scene.items.map(\.style)
        style.fills = [.pattern(DiagramPattern("stripes.diagonal")), .pattern(DiagramPattern("dots.fine"))]
        #expect(try map(source, style).scene.items.map(\.style) == plain)
    }

    @Test func noStyleChangesNothing() throws {
        #expect(try map(MapDiagramsTests.world, DiagramStyle()).scene.items.map(\.style) == map(MapDiagramsTests.world, nil).scene.items.map(\.style))
    }

    @Test func coloursOfTheMapWin() throws {
        let source = #"""
        {"schemaVersion": 1, "preset": {"id": "S01", "version": 1},
         "layers": [{"id": "land", "source": {"kind": "catalog", "role": "land"}, "portrayal": "area", "style": {"fill": "#123456"}}]}
        """#
        #expect(paints(try map(source, Self.light)).contains("#123456"))
    }

    /// Blue water beside blue data would read as data.
    @Test func waterIsGreyWhereTheDataIsBlue() {
        let colors = MapColors(background: .rgb(255, 255, 255), accent: .rgb(0, 0x88, 0xFF))
        let plain = OKLab.from(ThemeDefinition.reference.styled(by: colors, showsData: false).water)
        let data = OKLab.from(ThemeDefinition.reference.styled(by: colors, showsData: true).water)
        #expect(plain.z < -0.01 && abs(data.z) < 0.005)
    }

    @Test func sevenPoliticalClassesDifferWithTwoColours() {
        let theme = ThemeDefinition.politicalAtlas.styled(by: MapColors(palette: [.rgb(0xC2, 0x18, 0x5B), .rgb(0, 0x79, 0x6B)]), showsData: false)
        #expect(Set(theme.politicalClasses.map(\.description)).count == 7)
    }

    /// Only a dark background: ink and names turn light.
    @Test func aMissingInkSuitsTheBackground() {
        let theme = ThemeDefinition.reference.styled(by: MapColors(background: .rgb(0x10, 0x14, 0x18)), showsData: false)
        #expect(theme.labels.ink.contrast(with: .rgb(0x10, 0x14, 0x18)) >= 4.5)
    }
}
