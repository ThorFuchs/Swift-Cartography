// SPDX-License-Identifier: Apache-2.0
@testable import CartographyMap
import CartographyProjection
import Foundation
import Testing

@Suite("Gradients and patterns")
struct MapFillTests {
    static let blue = Paint.rgb(0, 0x88, 0xFF), green = Paint.rgb(0x34, 0xC7, 0x59), pale = Paint.rgb(0xCC, 0xE7, 0xFF)
    static let stripes = MapFill.tile(MapTile(width: 8, height: 6, background: pale, shapes: [
        .init(.polygon([0, 0, 4, 0, 0, 3]), paint: blue), .init(.ellipse(centerX: 4, centerY: 3, radiusX: 1, radiusY: 0.5), paint: green)]))
    static let fade = MapFill.gradient(angle: 90, stops: [.init(offset: 0, paint: pale), .init(offset: 1, paint: green)])

    func theme(_ fills: [MapFill?], accent: Paint? = nil, theme: ThemeDefinition = .politicalAtlas) -> ThemeDefinition {
        theme.styled(by: MapColors(accent: accent, palette: [Self.blue, Self.green], fills: fills), showsData: false)
    }

    /// Each class of the palette has its pattern once, the others are tints. Markers, lines and names have none.
    @Test func areasThatStandForACategoryTakeThem() {
        let made = theme([Self.stripes, Self.fade])
        #expect(made.classPatterns == [Self.stripes, Self.fade] && made.politicalClasses.count == 7)
        #expect(made.input[.area]?.pattern == Self.stripes && made.focusPattern == Self.stripes)
        #expect(made.input[.point]?.pattern == nil && made.roles.values.allSatisfy { $0.pattern == nil } && made.legendPanel.pattern == nil)
        // The accent takes the pattern of its own place, and none when the palette does not hold it.
        #expect(theme([nil, Self.fade], accent: Self.green).focusPattern == Self.fade)
        #expect(theme([Self.stripes], accent: .rgb(1, 2, 3)).focusPattern == nil)
        #expect(MapColors(palette: [.none, Self.green], fills: [Self.stripes, Self.fade]).fills == [Self.fade])
    }

    @Test func brokenFillsKeepTheColour() {
        let broken: [MapFill] = [.gradient(angle: .nan, stops: [.init(offset: 0, paint: Self.pale), .init(offset: 1, paint: Self.blue)]),
                                 .gradient(angle: 0, stops: [.init(offset: 0, paint: Self.blue)]),
                                 .gradient(angle: 0, stops: [.init(offset: 1, paint: Self.pale), .init(offset: 0, paint: Self.blue)]),
                                 .tile(MapTile(width: 0, height: 8, background: Self.pale, shapes: []))]
        for fill in broken { #expect(theme([fill]).focusPattern == nil && theme([fill]).input[.area] == theme([]).input[.area]) }
    }

    /// A colour that the map itself sets wins over the pattern of the document.
    @Test func coloursOfTheMapWin() {
        var style = ResolvedStyle(fill: Self.blue, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0, pattern: Self.stripes)
        #expect(style.overridden(by: LayerStyle(stroke: Self.green)).pattern == Self.stripes)
        #expect(style.overridden(by: LayerStyle(fill: Self.green)).pattern == nil)
        style.fill = Self.green
        #expect(style.pattern == nil)
    }

    @Test func gradientsRunFromEdgeToEdge() {
        for (angle, from, to) in [(0.0, (0.0, 0.5), (1.0, 0.5)), (90, (0.5, 0), (0.5, 1)), (45, (0, 0), (1, 1)), (180, (1, 0.5), (0, 0.5))] {
            let (a, b) = MapFill.ends(angle: angle)
            #expect([a.x - from.0, a.y - from.1, b.x - to.0, b.y - to.1].allSatisfy { abs($0) < 1e-9 }, "\(angle)")
        }
    }

    /// One definition for each fill, however many areas use it.
    @Test func svgDefinesEachFillOnce() throws {
        let square = PlanarGeometry(polygons: [[[PlanarPoint(x: 0, y: 0), PlanarPoint(x: 9, y: 0), PlanarPoint(x: 9, y: 9)]]])
        func item(_ pattern: MapFill?) -> SceneItem {
            SceneItem(kind: .area, layer: "a", feature: nil, isFocus: false, area: square, outline: PlanarGeometry(), points: [],
                      style: ResolvedStyle(fill: Self.blue, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0, pattern: pattern))
        }
        let frame = try MapFrame(width: 20, height: 20)
        let svg = SVGRenderer(idPrefix: "m-").render(MapScene(frame: frame, items: [item(Self.stripes), item(nil), item(Self.fade), item(Self.stripes)]))
        #expect(svg.components(separatedBy: "<pattern ").count == 2 && svg.components(separatedBy: "<linearGradient ").count == 2)
        #expect(svg.components(separatedBy: "url(#m-fill1)").count == 3 && svg.components(separatedBy: "url(#m-fill2)").count == 2)
        #expect(svg.contains("<polygon points=\"0,0 4,0 0,3\" fill-rule=\"evenodd\" fill=\"\(Self.blue)\"/>"))
        #expect(svg.contains("x1=\"0.5\" y1=\"0\" x2=\"0.5\" y2=\"1\""))
        #expect(!SVGRenderer().render(MapScene(frame: frame, items: [item(nil)])).contains("defs"))
    }
}
