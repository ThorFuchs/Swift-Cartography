// SPDX-License-Identifier: Apache-2.0
import CartographyDetail
import CartographyMap
import DiagramKit
import Foundation
@testable import MapDiagrams
import Testing

@Suite("MapDiagrams engine")
struct MapDiagramsTests {
    static let world = #"{"schemaVersion": 1, "preset": {"id": "S02", "version": 1}, "labels": {"mode": "on", "locale": "de"}}"#

    @Test func descriptorNamesLanguageFilesAndData() {
        let d = MapDiagramEngine.descriptor
        #expect(d.language == .map && d.fenceNames == ["map"] && d.fileExtensions == ["map.json"])
        #expect(d.engineVersion == "swift-cartography-0.6.0+natural-earth-v5.1.2-standard-50m-r2")
        #expect(d.upstreamVersion == "natural-earth-v5.1.2-standard-50m-r2" && !d.supportsDarkAppearance)
    }

    @Test func aDocumentWithoutFrameTakesTheRequestSizeOrTheDefault() throws {
        let sized = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: Self.world,
                                                                chartSize: DiagramSize(width: 640, height: 360)))
        #expect(sized.scene.frame.width == 640 && sized.scene.frame.height == 360)
        let plain = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: Self.world))
        #expect(plain.scene.frame.width == 800 && plain.scene.frame.height == 500)
        #expect(plain.catalogID == "natural-earth-v5.1.2-standard-50m-r2")
        #expect(!plain.scene.labels.isEmpty)
        let framed = #"{"schemaVersion": 1, "preset": {"id": "S01", "version": 1}, "frame": {"width": 300, "height": 200}}"#
        let own = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: framed, chartSize: DiagramSize(width: 900, height: 900)))
        #expect(own.scene.frame.width == 300, "the document's frame wins")
    }

    @Test func authorInputsTravelInTheDocument() throws {
        let source = #"""
        {"schemaVersion": 1, "preset": {"id": "S11", "version": 1},
         "subject": {"kind": "world"}, "extent": {"kind": "world"},
         "layers": [{"id": "land", "source": {"kind": "catalog", "role": "land"}, "portrayal": "area"},
                    {"id": "stops", "source": {"kind": "input", "id": "stops"}, "portrayal": "point"}],
         "labels": {"mode": "on"},
         "inputs": {"stops": [{"id": "a", "geometry": {"type": "point", "coordinate": [13.4, 52.5]}, "label": "Berlin office"}]}}
        """#
        let map = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: source))
        #expect(map.scene.labels.contains { $0.text == "Berlin office" })
    }

    @Test func errorsNameTheirPlace() {
        #expect(throws: DiagramError.parse(DiagramDiagnostic(message: "unexpected character", line: 2, column: 5, utf16Offset: 22))) {
            try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: "{\"schemaVersion\":\n    }"))
        }
        do {
            _ = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: #"{"schemaVersion": 1, "colour": "red"}"#))
            Issue.record("unknown member accepted")
        } catch {
            #expect("\(error)".contains("$") && "\(error)".contains("colour"))
        }
        #expect(throws: DiagramError.invalidOptions("idPrefix must be 1 to 64 ASCII letters, digits, - or _, starting with a letter")) {
            try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: Self.world, idPrefix: "1x"))
        }
        #expect(throws: DiagramError.unsupportedLanguage(DiagramLanguage(id: "mermaid")!)) {
            try MapDiagramEngine.resolve(DiagramRequest(language: DiagramLanguage(id: "mermaid")!, source: ""))
        }
        #expect(throws: DiagramError.tooLong(limit: MapDiagramEngine.maximumSourceLength)) {
            try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: String(repeating: " ", count: MapDiagramEngine.maximumSourceLength + 1)))
        }
    }

    @Test func detailPackRegistersWithItsOwnVersion() throws {
        let pack = try CartographyDetail.pack()
        let registration = try #require(MapDiagramEngine.registrations(pack: pack).first)
        #expect(registration.descriptor.engineVersion == "swift-cartography-0.6.0+natural-earth-v5.1.2-detail-10m-r2")
        let svg = try MapDiagramEngine.svg(for: DiagramRequest(language: .map, source: #"{"schemaVersion": 1, "preset": {"id": "S07", "version": 1}, "subject": {"kind": "features", "refs": [{"kind": "admin0", "namespace": "naturalEarth:adm0A3", "value": "NOR"}]}}"#), pack: pack)
        #expect(svg.contains("natural-earth-v5.1.2-detail-10m-r2"))
    }

    @MainActor
    @Test func registryRendersOrExplainsThePlatform() async throws {
        let registry = try DiagramRegistry(MapDiagramEngine.registrations)
        let request = DiagramRequest(language: .map, source: Self.world)
        #if canImport(CoreGraphics) && canImport(CoreText)
        let artwork = try await registry.render(request)
        #expect(artwork.width == 800 && artwork.height == 500)
        #expect(artwork.pdf.starts(with: Array("%PDF".utf8)))
        #expect(artwork.svg?.hasPrefix("<svg") == true)
        #else
        await #expect(throws: DiagramError.self) { try await registry.render(request) }
        #endif
    }
}

@Suite("MapDiagrams examples")
struct MapDiagramsExampleTests {
    static let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Examples/MapDiagrams")

    @Test(arguments: ["world-political", "country-locator", "europe-albers", "japan-locator", "physical-alps", "route-with-stops",
                      "data-choropleth", "data-bivariate-choropleth", "data-density-contours", "data-hexbin", "data-bounding-boxes", "data-grid-contours",
                      "data-grid-raster", "data-voronoi", "data-valued-route", "data-vector-arrows", "data-spikes", "data-proportional-symbols", "data-distance-rings"])
    func validExamplesResolve(name: String) throws {
        let source = try String(contentsOf: Self.directory.appendingPathComponent("\(name).map.json"), encoding: .utf8)
        let map = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: source))
        #expect(!map.scene.items.isEmpty)
        #expect((map.data != nil) == name.hasPrefix("data-"))
        if let data = map.data { #expect(data.clipped == 0) }
    }

    @Test func theInvalidExampleFailsWithItsReason() throws {
        let source = try String(contentsOf: Self.directory.appendingPathComponent("invalid-unknown-preset.map.json"), encoding: .utf8)
        do {
            _ = try MapDiagramEngine.resolve(DiagramRequest(language: .map, source: source))
            Issue.record("S99 accepted")
        } catch {
            #expect("\(error)".contains("S99"))
        }
    }
}
