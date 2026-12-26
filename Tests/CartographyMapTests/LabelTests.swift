// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO
@testable import CartographyMap
import CartographyNaturalEarth
import CartographyProjection
import Foundation
import Testing

@Suite("SC05b labels")
struct LabelTests {
    let zaf = FeatureRef.admin0(iso3166Alpha3: "ZAF")

    func layers(places: Bool = true) throws -> [LayerSpec] {
        var out = [try LayerSpec(id: "countries", source: .catalog(.countries), portrayal: .area)]
        if places { out.append(try LayerSpec(id: "places", source: .catalog(.populatedPlaces), portrayal: .point)) }
        return out
    }

    func southernAfrica(_ labels: LabelPolicy, layers: [LayerSpec]? = nil) throws -> ResolvedMap {
        let b = try BoundsSpec(west: 14, south: -35.5, east: 34, north: -21)
        let request = MapRequest(preset: PresetRef(id: "S11", version: 1), subject: .bounds(b), extent: .bounds(b),
                                 layers: try layers ?? self.layers(), frame: frame(640, 520, padding: 0), labels: labels)
        return try plainResolver(pack: fixturePack).resolve(try Presets.expand(request))
    }

    @Test(arguments: ["southern-africa-de", "russia-ar", "world-peaks", "labelled-route", "world-political-de"])
    func examplesDecodeExpandAndCanonicalizeStably(name: String) throws {
        let spec = try Presets.expand(try MapWire.decodeRequest(try example(name, wave: "SC05b")))
        let canonical = try MapWire.canonical(spec)
        let again = try Presets.expand(try MapWire.decodeRequest(Array(canonical.utf8)))
        #expect(try MapWire.canonical(again) == canonical)
        #expect(spec.labels.mode == .on)
    }

    @Test func nativeAndWireLabelPoliciesExpandToTheSameSpec() throws {
        let b = try BoundsSpec(west: 14, south: -35.5, east: 34, north: -21)
        let native = MapRequest(preset: PresetRef(id: "S11", version: 1), subject: .bounds(b), extent: .bounds(b),
                                layers: try layers(), frame: frame(640, 520, padding: 0), labels: try .on(locale: "de"),
                                decorations: [.water])
        let wire = try MapWire.decodeRequest(try example("southern-africa-de", wave: "SC05b"))
        #expect(try MapWire.canonical(Presets.expand(native)) == MapWire.canonical(Presets.expand(wire)))
    }

    @Test func localeSelectsNamesAndFallsBackInDeclaredOrder() throws {
        let de = try southernAfrica(try .on(locale: "de"))
        #expect(de.scene.labels.contains { $0.text == "Südafrika" && $0.nameKey == "names.localized.de" })
        #expect(de.scene.labels.contains { $0.text == "Kapstadt" })
        // An unknown language falls back to the next declared locale, then to the provider label.
        let fr = try southernAfrica(try .on(locale: "xx", fallbackLocales: ["fr"]))
        #expect(fr.scene.labels.contains { $0.text == "Afrique du Sud" && $0.nameKey == "names.localized.fr" })
        #expect(fr.labels!.layers.allSatisfy { $0.fallbacks == $0.placed })
        let original = try southernAfrica(try .on(locale: "xx"))
        #expect(original.scene.labels.contains { $0.text == "South Africa" && $0.nameKey == "names.label" })
        // No locale: the provider's original label, not a fallback.
        let plain = try southernAfrica(try .on())
        #expect(plain.labels!.layers.allSatisfy { $0.fallbacks == 0 })
    }

    @Test func chineseScriptFollowsTagScriptOrRegion() throws {
        #expect(LanguageTag.candidates("zh") == ["zh", "zh-Hans"])
        #expect(LanguageTag.candidates("zh-TW") == ["zh-TW", "zh-Hant"])
        #expect(LanguageTag.candidates("zh-Hant-HK") == ["zh-Hant-HK", "zh-Hant"])
        #expect(LanguageTag.candidates("de-CH") == ["de-CH", "de"])
        let hant = try southernAfrica(try .on(locale: "zh-TW"))
        let hans = try southernAfrica(try .on(locale: "zh"))
        let southAfrica = try #require(try fixturePack.features(in: "admin0-countries").first { $0.properties["identifiers.naturalEarthAdm0A3"]?.stringValue == "ZAF" })
        #expect(hant.scene.labels.contains { $0.text == southAfrica.localizedName("zh-Hant") && $0.nameKey == "names.localized.zh-Hant" })
        #expect(hans.scene.labels.contains { $0.text == southAfrica.localizedName("zh-Hans") && $0.nameKey == "names.localized.zh-Hans" })
    }

    @Test func overridesWinAndRightToLeftIsMarked() throws {
        let policy = try LabelPolicy(locale: "ar", overrides: [try LabelOverride(ref: zaf, text: "Suid-Afrika")])
        let map = try southernAfrica(policy)
        let label = try #require(map.scene.labels.first { $0.text == "Suid-Afrika" })
        #expect(label.nameKey == "override" && !label.rightToLeft)
        let arabic = map.scene.labels.filter { $0.nameKey == "names.localized.ar" }
        #expect(!arabic.isEmpty && arabic.allSatisfy { $0.rightToLeft })
        let svg = SVGRenderer().render(map)
        #expect(svg.contains("xml:lang=\"ar\" direction=\"rtl\""))
        #expect(svg.contains(">Suid-Afrika</text>"))
    }

    @Test func localeNeverChangesGeometry() throws {
        func geometry(_ map: ResolvedMap) -> String { SVGRenderer().render(MapScene(frame: map.scene.frame, items: map.scene.items)) }
        let off = try southernAfrica(.off)
        for locale in ["de", "ar", "zh-Hans", "he", "ru"] {
            let map = try southernAfrica(try .on(locale: locale))
            #expect(geometry(map) == geometry(off))
            #expect(map.projection == off.projection)
        }
        #expect(off.scene.labels.isEmpty && off.labels == nil)
    }

    @Test func placementIsDeterministicAndCollisionFree() throws {
        for locale in ["de", "ar", "zh-Hans"] {
            let a = try southernAfrica(try .on(locale: locale))
            let b = try southernAfrica(try .on(locale: locale))
            #expect(a.scene.labels == b.scene.labels)
            #expect(SVGRenderer().render(a) == SVGRenderer().render(b))
            let labels = a.scene.labels
            #expect(!labels.isEmpty)
            for (i, l) in labels.enumerated() {
                #expect(l.box.x0 >= 0 && l.box.y0 >= 0 && l.box.x1 <= 640 && l.box.y1 <= 520)
                for m in labels[(i + 1)...] {
                    let overlap = l.box.x0 < m.box.x1 && m.box.x0 < l.box.x1 && l.box.y0 < m.box.y1 && m.box.y0 < l.box.y1
                    #expect(!overlap, "\(l.text) overlaps \(m.text)")
                }
            }
            // Point labels keep clear of every marker but their own.
            let markers = a.scene.items.filter { $0.kind == .point }
            for l in labels where l.position != "center" {
                for item in markers where item.feature != l.feature {
                    for p in item.points {
                        let r = item.style.markerSize
                        let hit = p.x + r > l.box.x0 && p.x - r < l.box.x1 && p.y + r > l.box.y0 && p.y - r < l.box.y1
                        #expect(!hit, "\(l.text) covers a marker")
                    }
                }
            }
        }
    }

    @Test func everyCandidateIsAccountedFor() throws {
        let map = try southernAfrica(try .on(locale: "de"))
        for layer in map.labels!.layers {
            #expect(layer.candidates == layer.placed + layer.suppressed.values.reduce(0, +))
            #expect(layer.nameKeys.values.reduce(0, +) == layer.placed)
        }
        let listed = map.labels!.suppressedLabels.count
        let counted = map.labels!.layers.flatMap { $0.suppressed }.filter { $0.key != .rankFiltered }.map(\.value).reduce(0, +)
        #expect(listed == counted)
        // Capitals come first among places.
        let places = map.scene.labels.filter { $0.layer == "places" }
        let firstOrdinary = places.firstIndex { $0.weight == 400 } ?? places.count
        #expect(places[..<firstOrdinary].allSatisfy { $0.weight == 600 })
    }

    @Test func densityAndPaddingChangeCoverageNotGeometry() throws {
        func world(_ density: LabelPolicy.Density) throws -> ResolvedMap {
            let request = MapRequest(preset: PresetRef(id: "S02", version: 1), layers: try layers(), frame: frame(960, 500, padding: 8),
                                     labels: try .on(locale: "de", density: density))
            return try plainResolver(pack: fixturePack).resolve(try Presets.expand(request))
        }
        let low = try world(.low), high = try world(.high)
        #expect(SVGRenderer().render(MapScene(frame: low.scene.frame, items: low.scene.items)) ==
                SVGRenderer().render(MapScene(frame: high.scene.frame, items: high.scene.items)))
        #expect(low.scene.labels.count < high.scene.labels.count)
        #expect((low.labels!.layers.first { $0.id == "places" }?.suppressed[.rankFiltered] ?? 0) > 0)
    }

    @Test func areasWithoutRoomAreSuppressedButTheSubjectIsNot() throws {
        // Lesotho's name is wider than Lesotho on a small frame; as a highlighted subject it is still labelled.
        let small = try MapFrame(width: 260, height: 220, unit: .pt, padding: 0)
        let b = try BoundsSpec(west: 14, south: -35.5, east: 34, north: -21)
        let base = MapRequest(preset: PresetRef(id: "S11", version: 1), subject: .bounds(b), extent: .bounds(b),
                              layers: try layers(places: false), frame: small, labels: try .on())
        let plain = try plainResolver(pack: fixturePack).resolve(try Presets.expand(base))
        #expect(plain.labels!.suppressedLabels.contains { $0.text == "Lesotho" && $0.reason == .doesNotFit })
        var focused = base
        focused.subject = .features([.admin0(iso3166Alpha3: "LSO")])
        focused.focus = .highlight
        let map = try plainResolver(pack: fixturePack).resolve(try Presets.expand(focused))
        #expect(map.scene.labels.contains { $0.text == "Lesotho" })
    }

    @Test func elevationAndAuthorLabels() throws {
        let peaks = try plainResolver(pack: fixturePack).resolve(try Presets.expand(try MapWire.decodeRequest(try example("world-peaks", wave: "SC05b"))))
        #expect(peaks.scene.labels.contains { $0.text == "Mount Everest 8848 m" })
        let inputs = try MapWire.decodeInputs([UInt8](try Data(contentsOf: repository.appendingPathComponent("Examples/MapDeclarations/SC05b/labelled-route.inputs.json"))))
        let route = try plainResolver(pack: fixturePack, inputs: inputs).resolve(try Presets.expand(try MapWire.decodeRequest(try example("labelled-route", wave: "SC05b"))))
        #expect(Set(route.scene.labels.map(\.text)) == ["Frankfurt am Main", "Singapur", "Sydney", "Santiago de Chile"])
        #expect(route.scene.labels.allSatisfy { $0.nameKey == "input" })
    }

    @Test func unadmittedLabelRequestsAreErrors() throws {
        let rivers = try LayerSpec(id: "rivers", source: .catalog(.rivers), portrayal: .line, labels: try LayerLabelPolicy(mode: .on))
        #expect(throws: MapError.self) { try southernAfrica(try .on(), layers: [rivers]) }
        let countries = try LayerSpec(id: "c", source: .catalog(.countries), portrayal: .area, labels: try LayerLabelPolicy(fields: [.name, .elevation]))
        #expect(throws: MapError.invalid("layer c: the elevation label field needs elevationPoints")) { try southernAfrica(try .on(), layers: [countries]) }
        // Global off wins: no error, no labels.
        let off = try southernAfrica(.off, layers: [rivers])
        #expect(off.scene.labels.isEmpty)
        #expect(throws: MapError.self) { try LabelPolicy(locale: "d") }
        #expect(throws: MapError.self) { try LabelPolicy(mode: .off, locale: "de") }
        #expect(throws: MapError.self) { try LayerLabelPolicy(fields: [.elevation]) }

        func wire(_ labels: String) throws -> MapRequest {
            try MapWire.decodeRequest(Array("{\"schemaVersion\":1,\"preset\":{\"id\":\"S01\",\"version\":1},\"frame\":{\"width\":100,\"height\":100},\"labels\":\(labels)}".utf8))
        }
        #expect(throws: MapError.wire(path: "$.labels", reason: "labels off takes no other members")) { try wire("{\"mode\":\"off\",\"locale\":\"de\"}") }
        #expect(throws: MapError.unsupported("$.labels.nameForm (short and formal names are not admitted yet)")) { try wire("{\"mode\":\"on\",\"nameForm\":\"short\"}") }
        #expect(throws: MapError.self) { try wire("{\"mode\":\"on\",\"density\":\"dense\"}") }
        #expect(throws: MapError.self) { try wire("{\"mode\":\"on\",\"locale\":null}") }
        let missing = try Presets.expand(MapRequest(preset: PresetRef(id: "S01", version: 1), frame: frame(),
                                                    labels: try LabelPolicy(overrides: [try LabelOverride(ref: .admin0(iso3166Alpha3: "XXX"), text: "x")])))
        #expect(throws: MapError.featureNotFound(.admin0(iso3166Alpha3: "XXX"))) { try plainResolver(pack: fixturePack).resolve(missing) }
    }

    @Test func metricsComeFromThePinnedFaces() throws {
        let lock = try JSONValue(parsing: [UInt8](try Data(contentsOf: repository.appendingPathComponent("Data/SourceLocks/label-fonts.json"))))
        let hashes = try #require(lock["faces"]?.arrayValue).compactMap { $0["sha256"]?.stringValue }
        #expect(hashes == [LabelFontFace.regular.sha256, LabelFontFace.semibold.sha256,
                           LabelFontFace.interRegular.sha256, LabelFontFace.interSemibold.sha256])
        let berlin = TextMeasure.of("Berlin", face: .regular, size: 10)
        #expect(berlin.measuredScalars == 6 && berlin.estimatedScalars == 0 && !berlin.rightToLeft)
        let expected = "Berlin".unicodeScalars.map { LabelFontFace.regular.advance($0).em }.reduce(0, +) * 10
        #expect(abs(berlin.width - expected) < 1e-9)
        #expect(TextMeasure.of("Berlin", face: .semibold, size: 10).width > berlin.width)
        let arabic = TextMeasure.of("القاهرة", face: .regular, size: 10)
        #expect(arabic.estimatedScalars == 7 && arabic.rightToLeft)
        #expect(TextMeasure.of("北京", face: .regular, size: 10).width == 20)
        #expect(TextMeasure.of("תל אביב", face: .regular, size: 10).rightToLeft)
    }
}
