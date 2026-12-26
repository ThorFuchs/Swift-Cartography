// SPDX-License-Identifier: Apache-2.0
import CartographyCore
@testable import CartographyMap
import CartographyNaturalEarth
@testable import CartographyProjection
import Foundation
import Testing

@Suite("SC06 extended profiles")
struct ExtendedTests {
    @Test(arguments: ["compare-world", "compare-norway-fjords", "compare-aegean", "compare-indonesia", "compare-chile-fjords",
                      "compare-caribbean", "physical-alps", "physical-world", "airports-europe"])
    func examplesDecodeExpandAndCanonicalizeStably(name: String) throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example(name, wave: "SC06")))
        let canonical = try MapWire.canonical(spec)
        #expect(try MapWire.canonical(Presets.expand(try MapWire.decodeRequest(Array(canonical.utf8)))) == canonical)
    }

    @Test func physicalPresetIsExactAndReplaceable() throws {
        let spec = try Presets.expand(MapRequest(preset: PresetRef(id: "S12", version: 1), frame: frame()))
        #expect(spec.layers.map(\.id) == ["land", "lakes", "rivers", "coastlines", "peaks"])
        #expect(spec.layers.last?.labels.fields == [.name, .elevation])
        #expect(spec.labels == .off)
        var request = MapRequest(preset: PresetRef(id: "S12", version: 1), frame: frame())
        request.layers = []
        #expect(try Presets.expand(request).layers.isEmpty)
    }

    @Test func simplificationStaysWithinToleranceAndIsDeterministic() throws {
        // A noisy line: every original vertex stays within the tolerance of the simplified chain.
        let line = (0...400).map { i in PlanarPoint(x: Double(i) * 0.5, y: sin(Double(i) * 0.37) * 0.3 + Double(i % 7) * 0.02) }
        let ring = (0..<360).map { i in PlanarPoint(x: 100 + 40 * cos(Double(i) * .pi / 180), y: 100 + 40 * sin(Double(i) * .pi / 180)) }
        let tiny = [PlanarPoint(x: 0, y: 0), PlanarPoint(x: 0.1, y: 0), PlanarPoint(x: 0.1, y: 0.1)]
        let g = PlanarGeometry(lines: [line, [PlanarPoint(x: 5, y: 5), PlanarPoint(x: 5.05, y: 5.05)]], polygons: [[ring], [tiny]])
        let s = g.simplified(tolerance: 0.5)
        #expect(s.lines.count == 1, "a line below the tolerance is dropped")
        #expect(s.polygons.count == 1, "a ring below tolerance² is dropped")
        #expect(s.vertexCount < g.vertexCount / 4)
        let kept = s.lines[0]
        #expect(kept.first == line.first && kept.last == line.last)
        let index = SegmentIndex([kept], cell: 4)
        #expect(index.distances(from: [line]).allSatisfy { $0 <= 0.5 + 1e-9 })
        #expect(s.polygons[0][0].count >= 3)
        #expect(s.svgPathData(digits: 2) == g.simplified(tolerance: 0.5).svgPathData(digits: 2))
        #expect(g.simplified(tolerance: 0).svgPathData() == g.svgPathData())
    }

    @Test func comparisonOfACatalogWithItselfHasNoDeviation() throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example("compare-world", wave: "SC06")))
        let r = plainResolver(pack: fixturePack)
        let c = try DetailComparison.compare(spec, standard: r, detail: r, outlineLayers: ["coastlines"])
        #expect(c.deviationMax == 0 && c.beyondTolerance == 0)
        #expect(c.standard.vertices == c.detail.vertices && c.standard.svgBytes == c.detail.svgBytes)
        #expect(c.standard.simplifiedSVGBytes < c.standard.svgBytes)
    }

    @Test func iataFieldIsAppendedOnlyForAirports() throws {
        let airports = try LayerSpec(id: "a", source: .catalog(.airports), portrayal: .point,
                                     labels: try LayerLabelPolicy(mode: .on, fields: [.name, .iata]))
        let map = try plainResolver(pack: fixturePack).resolve(try Presets.expand(MapRequest(subject: .world, extent: .world, layers: [airports],
                                                                                         frame: frame(960, 500), labels: try .on())))
        let receipt = try #require(map.labels?.layers.first)
        let coded = map.scene.labels.filter { $0.text.hasSuffix(")") }
        #expect(coded.count + receipt.missingFields == receipt.placed)
        #expect(coded.allSatisfy { $0.text.range(of: #" \([A-Z0-9]{3}\)$"#, options: .regularExpression) != nil })
        let ports = try LayerSpec(id: "p", source: .catalog(.ports), portrayal: .point, labels: try LayerLabelPolicy(mode: .on, fields: [.name, .iata]))
        #expect(throws: MapError.invalid("layer p: the iata label field needs airports")) {
            try plainResolver(pack: fixturePack).resolve(try Presets.expand(MapRequest(subject: .world, extent: .world, layers: [ports],
                                                                                     frame: frame(), labels: try .on())))
        }
    }
}
