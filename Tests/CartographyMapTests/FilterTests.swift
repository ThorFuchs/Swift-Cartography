// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO
@testable import CartographyMap
import CartographyNaturalEarth
import Foundation
import Testing

@Suite("Typed layer filters")
struct FilterTests {
    let resolver = plainResolver(pack: fixturePack)

    func places(_ filter: LayerFilter?, role: CatalogRole = .populatedPlaces, portrayal: LayerSpec.Portrayal = .point) throws -> LayerReceipt {
        let layer = try LayerSpec(id: "l", source: .catalog(role), portrayal: portrayal, filter: filter)
        let map = try resolver.resolve(try Presets.expand(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: 0),
                                                                    layers: [layer], frame: frame())))
        return map.layers[0]
    }

    @Test func capitalStatusFollowsTheFeatureClass() throws {
        // The fixture holds 7 Admin-0 capitals and 54 Admin-1 capitals among 137 places.
        let national = try places(.capitalStatus([.national]))
        #expect(national.selected == 7)
        #expect(national.filteredOut == 130)
        #expect(try places(.capitalStatus([.regional])).selected == 54)
        #expect(try places(.capitalStatus([.none])).selected == 76)
    }

    @Test func adminWithinIsACodeRelation() throws {
        #expect(try places(.adminWithin(.admin0(iso3166Alpha3: "ZAF"))).selected == 13)
        #expect(try places(.adminWithin(.admin0(iso3166Alpha3: "LSO"))).selected == 1)
        #expect(throws: MapError.featureNotFound(.admin0(iso3166Alpha3: "XXX"))) {
            try places(.adminWithin(.admin0(iso3166Alpha3: "XXX")))
        }
    }

    @Test func rankFeatureClassAndCombinators() throws {
        // SCALERANK 0, 1, 2 and 3: 2 + 1 + 2 + 32 places.
        #expect(try places(.rank(maxRank: 3)).selected == 37)
        #expect(try places(.featureClass(["scientific station"])).selected == 40)
        #expect(try places(.not(.featureClass(["Scientific station"]))).selected == 97)
        let zafCapitals = try places(.and([.adminWithin(.admin0(iso3166Alpha3: "ZAF")), .capitalStatus([.national])]))
        // Natural Earth classes Pretoria, Cape Town, Bloemfontein and Johannesburg (seat of the Constitutional Court, ADM0CAP 0) as Admin-0 capitals.
        #expect(zafCapitals.selected == 4)
        #expect(try places(.or([.adminWithin(.admin0(iso3166Alpha3: "LSO")), .adminWithin(.admin0(iso3166Alpha3: "FJI"))])).selected == 2)
    }

    @Test func idsSelectCountriesByAliasOrIdentity() throws {
        let byAlias = try places(.ids([.admin0(iso3166Alpha3: "ZAF"), .admin0(iso3166Alpha3: "LSO")]), role: .countries, portrayal: .area)
        #expect(byAlias.selected == 2)
        let byID = try places(.ids([FeatureRef(namespace: .featureID, value: "natural-earth/admin0:1159321027")]), role: .countries, portrayal: .area)
        #expect(byID.selected == 1)
    }

    @Test func intersectsBoundsIsExactForEveryGeometryKind() throws {
        let southernAfrica = try BoundsSpec(west: 10, south: -40, east: 40, north: -20)
        #expect(try places(.intersectsBounds(southernAfrica)).selected == 14)
        // Countries meet the box by their edges or because the box lies inside them.
        let countries = try places(.intersectsBounds(southernAfrica), role: .countries, portrayal: .area)
        #expect(countries.selected == 2)
        let inner = try BoundsSpec(west: 24, south: -31, east: 25, north: -30)
        #expect(try places(.intersectsBounds(inner), role: .countries, portrayal: .area).selected == 1)
        // A box across the antimeridian finds Fiji.
        let pacific = try BoundsSpec(west: 170, south: -25, east: -170, north: -10, longitudeMode: .crossesAntimeridian)
        #expect(try places(.intersectsBounds(pacific), role: .countries, portrayal: .area).selected == 1)
    }

    @Test func segmentAndRingPrimitives() {
        let box = (0.0, 0.0, 10.0, 10.0)
        #expect(GeoBoxTest.segment((-5, 5), (15, 5), meets: box))
        #expect(GeoBoxTest.segment((-5, -5), (-1, 20), meets: box) == false)
        #expect(GeoBoxTest.segment((10, 10), (20, 20), meets: box))
        #expect(GeoBoxTest.inside((5, 5), ring: [(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)]))
        #expect(GeoBoxTest.inside((15, 5), ring: [(0, 0), (10, 0), (10, 10), (0, 10), (0, 0)]) == false)
    }

    @Test func threeValuedLogicNeverLetsUnknownPass() {
        #expect(FilterTruth.all([.yes, .unknown]) == .unknown)
        #expect(FilterTruth.all([.no, .unknown]) == .no)
        #expect(FilterTruth.any([.no, .unknown]) == .unknown)
        #expect(FilterTruth.any([.yes, .unknown]) == .yes)
        #expect(FilterTruth.unknown.negated == .unknown)
    }

    @Test func vocabularyAndBoundsAreChecked() throws {
        #expect(throws: MapError.invalid("layer l: filter featureClass: Megacity is not a populatedPlaces class (admitted: Admin-0 capital, Admin-0 capital alt, Admin-0 region capital, Admin-1 capital, Admin-1 region capital, Populated place, Historic place, Scientific station, Meteorological Station)")) {
            try LayerSpec(id: "l", source: .catalog(.populatedPlaces), portrayal: .point, filter: .featureClass(["Megacity"]))
        }
        #expect(throws: MapError.invalid("layer l: filter rank: land has no audited rank")) {
            try LayerSpec(id: "l", source: .catalog(.land), portrayal: .area, filter: .rank(maxRank: 2))
        }
        #expect(throws: MapError.invalid("layer l: filter capitalStatus applies to populatedPlaces only")) {
            try LayerSpec(id: "l", source: .catalog(.airports), portrayal: .point, filter: .capitalStatus([.national]))
        }
        #expect(throws: MapError.invalid("layer l: filters apply to catalog layers")) {
            try LayerSpec(id: "l", source: .subject, portrayal: .area, filter: .rank(maxRank: 2))
        }
        var deep = LayerFilter.rank(maxRank: 1)
        for _ in 0..<LayerFilter.maxDepth { deep = .not(deep) }
        #expect(throws: MapError.invalid("layer l: filter nests deeper than \(LayerFilter.maxDepth)")) {
            try LayerSpec(id: "l", source: .catalog(.populatedPlaces), portrayal: .point, filter: deep)
        }
        // Classes are stored in their admitted spelling, so the canonical form is stable.
        let layer = try LayerSpec(id: "l", source: .catalog(.populatedPlaces), portrayal: .point, filter: .featureClass(["populated PLACE"]))
        #expect(layer.filter == .featureClass(["Populated place"]))
    }

    @Test func wireFormRoundTripsThroughCanonicalJSON() throws {
        let json = """
        {"schemaVersion": 1, "subject": {"kind": "world"}, "extent": {"kind": "world"},
         "projection": {"kind": "equalEarth"},
         "frame": {"width": 600, "height": 400},
         "layers": [{"id": "capitals", "source": {"kind": "catalog", "role": "populatedPlaces"}, "portrayal": "point",
                     "legend": {"mode": "label", "label": "National capitals"},
                     "filter": {"op": "and", "terms": [
                        {"op": "capitalStatus", "values": ["national"]},
                        {"op": "rank", "rankKind": "normalizedImportance", "maxRank": 4},
                        {"op": "not", "term": {"op": "adminWithin", "ref": {"kind": "admin0", "namespace": "iso3166-1:alpha3", "value": "RUS"}, "relation": "direct"}},
                        {"op": "intersectsBounds", "bounds": {"west": -180, "south": -90, "east": 180, "north": 90, "longitudeMode": "allLongitudes"}}]}}]}
        """
        let spec = try Presets.expand(try MapWire.decodeRequest(Array(json.utf8)))
        let canonical = try MapWire.canonical(spec)
        #expect(try MapWire.canonical(Presets.expand(MapWire.decodeRequest(Array(canonical.utf8)))) == canonical)
        let map = try resolver.resolve(spec)
        #expect(map.layers[0].selected == 6)
        #expect(throws: MapError.unsupported("$.layers[0].filter.relation other than direct (no admitted admin hierarchy)")) {
            try MapWire.decodeRequest(Array(#"{"schemaVersion":1,"frame":{"width":10,"height":10},"layers":[{"id":"a","source":{"kind":"catalog","role":"populatedPlaces"},"portrayal":"point","filter":{"op":"adminWithin","ref":{"kind":"admin0","namespace":"iso3166-1:alpha3","value":"ZAF"},"relation":"descendant"}}]}"#.utf8))
        }
    }
}
