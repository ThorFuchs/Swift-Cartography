// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO
@testable import CartographyNaturalEarth
import Foundation
import Testing

/// The committed fixture pack: Tools/NaturalEarthPack/build_pack.py --profile fixture.
let fixtureBytes: [UInt8] = {
    let url = Bundle.module.url(forResource: "Fixtures/natural-earth-v5.1.2-fixture-50m-r2", withExtension: "scpack")!
    return [UInt8](try! Data(contentsOf: url))
}()

let fixtureReceipt: JSONValue = {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Data/PackManifests/natural-earth-v5.1.2-fixture-50m-r2.json")
    return try! JSONValue(parsing: [UInt8](try! Data(contentsOf: url)))
}()

@Suite("SC04 pack format")
struct PackFormatTests {
    @Test func opensTheFixtureAndMatchesItsReceipt() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        #expect(pack.sha256 == fixtureReceipt["sha256"]?.stringValue)
        #expect(pack.byteCount == fixtureReceipt["bytes"]?.integerValue)
        #expect(pack.manifest.id == "natural-earth-v5.1.2-fixture-50m-r2")
        #expect(pack.manifest.detail == "50m")
        #expect(pack.manifest.release == "v5.1.2")
        #expect(pack.manifest.sourceCommit == "f1890d9f152c896d250a77557a5751a93d494776")
        #expect(pack.manifest.attribution.hasPrefix("Made with Natural Earth"))
        #expect(pack.layerRoles == ["admin0-countries", "populated-places", "land", "coastline",
                                    "rivers-lake-centerlines", "lakes", "elevation-points", "airports", "ports",
                                    "admin0-boundary-lines", "admin0-disputed-boundary-lines"])
        for layer in fixtureReceipt["layers"]?.arrayValue ?? [] {
            let role = try #require(layer["role"]?.stringValue)
            let features = try pack.features(in: role)
            #expect(features.count == layer["features"]?.integerValue, "\(role)")
            #expect(features.reduce(0) { $0 + $1.geometry.vertexCount } == layer["vertices"]?.integerValue, "\(role)")
        }
    }

    @Test func pointLayersDeclareNoEdgeModel() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        for info in pack.manifest.layers {
            #expect((info.geometry == .point) == (info.edges == nil), "\(info.role)")
        }
    }

    @Test func rejectsForeignBytes() {
        #expect(throws: PackError.notAPack) { try NaturalEarthPack(bytes: Array("not a pack at all".utf8)) }
    }

    @Test func rejectsAnotherMajorVersion() {
        var bytes = fixtureBytes
        bytes[8] = 2
        #expect(throws: PackError.unsupportedFormat(major: 2, minor: 0)) { try NaturalEarthPack(bytes: bytes) }
    }

    @Test func detectsACorruptedSection() throws {
        var bytes = fixtureBytes
        bytes[bytes.count - 5] ^= 0x01   // inside the names section
        #expect(throws: PackError.checksumMismatch(section: "names")) { try NaturalEarthPack(bytes: bytes) }
    }

    @Test func rejectsTruncationAndTrailingBytes() {
        #expect(throws: PackError.self) { try NaturalEarthPack(bytes: Array(fixtureBytes.dropLast(100))) }
        #expect(throws: PackError.malformed(section: "file", offset: fixtureBytes.count, reason: "trailing bytes")) {
            try NaturalEarthPack(bytes: fixtureBytes + [0])
        }
    }

    @Test func geometryCorruptionIsATypedErrorWhenChecksumsAreSkipped() throws {
        // Overwrite the first vertex longitude of the first admin0 ring with NaN.
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let start = pack.layerFeatureOffsets[0][0]
        let feature = try pack.feature(in: "admin0-countries", at: 0)
        guard case .place(let place) = feature.geometry else { Issue.record("not a place"); return }
        let lon = place.polygons[0].shell.vertices[0].longitude.degrees
        let needle = withUnsafeBytes(of: lon.bitPattern.littleEndian, Array.init)
        let end = pack.layerFeatureOffsets[0][1]
        let at = try #require((start..<end).first { Array(fixtureBytes[$0..<($0 + 8)]) == needle })
        var bytes = fixtureBytes
        bytes.replaceSubrange(at..<(at + 8), with: withUnsafeBytes(of: Double.nan.bitPattern.littleEndian, Array.init))
        let unchecked = try NaturalEarthPack(bytes: bytes, verifyChecksums: false)
        #expect(throws: CatalogError.pack(.invalidGeometry(layer: "admin0-countries", feature: 0, .nonFinite(.longitude)))) {
            try unchecked.feature(in: "admin0-countries", at: 0)
        }
    }
}

@Suite("SC04 import-to-pack fidelity")
struct FidelityTests {
    /// The SC01 GeoJSON fixtures hold the same countries in unmodified shapefile winding,
    /// extracted by a separate tool: every pack ring must be the reversed source ring, bit for bit.
    @Test(arguments: ["ata", "fji", "lso", "rus", "zaf"])
    func admin0RingsAreTheReversedSourceRings(code: String) throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CartographyIOTests/Fixtures/ne_50m_admin_0_\(code).geojson")
        let source = try JSONValue(parsing: [UInt8](try Data(contentsOf: url)))
        let sourceID = try #require(source["id"]?.stringValue.flatMap { Int64($0) })
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let feature = try #require(try pack.feature(FeatureID(namespace: "natural-earth/admin0", sourceID: sourceID)))
        #expect(feature.label == source["properties"]?["NAME"]?.stringValue)
        guard case .place(let place) = feature.geometry else { Issue.record("not a place"); return }
        let polygons = try #require(source["geometry"]?["coordinates"]?.arrayValue)
        #expect(place.polygons.count == polygons.count)
        for (polygon, sourcePolygon) in zip(place.polygons, polygons) {
            let rings = try #require(sourcePolygon.arrayValue)
            #expect(polygon.rings.count == rings.count)
            for (ring, sourceRing) in zip(polygon.rings, rings) {
                let expected = try #require(sourceRing.arrayValue).reversed().map { p in
                    (p.arrayValue![0].doubleValue!.bitPattern, p.arrayValue![1].doubleValue!.bitPattern)
                }
                let actual = ring.vertices.map { ($0.longitude.degrees.bitPattern, $0.latitude.degrees.bitPattern) }
                #expect(actual.elementsEqual(expected) { $0 == $1 })
            }
        }
    }

    @Test func groupedRiverKeepsEveryPartAndItsClass() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let ob = try #require(try pack.feature(FeatureID("natural-earth/rivers-lake-centerlines:1159111937")))
        #expect(ob.label == "Ob")
        #expect(ob.sourceRecords == [303, 304])
        guard case .paths(let parts) = ob.geometry else { Issue.record("not paths"); return }
        #expect(parts.count == 3)
        #expect(parts.allSatisfy { $0.featureClass == "River" })
        // The null shape is excluded, never decoded as an empty feature.
        #expect(try pack.feature(FeatureID("natural-earth/rivers-lake-centerlines:1159129677")) == nil)
    }

    @Test func groupedLakeTakesTheMostImportantRecordAndKeepsTheOtherSpelling() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let lake = try #require(try pack.feature(FeatureID("natural-earth/lakes:1159124029")))
        #expect(lake.sourceRecords == [241, 301])
        #expect(lake.label == "Ft. Peck Lake")
        #expect(lake.properties["names.variants.alias"] == .string("Fort Peck Lake"))
        guard case .place(let place) = lake.geometry else { Issue.record("not a place"); return }
        #expect(place.polygons.count == 2)
    }
}

@Suite("SC04 feature store")
struct FeatureStoreTests {
    @Test func identityLookupCoversIdentifiedAndGeometryOnlyLayers() throws {
        let store: any FeatureStore = try NaturalEarthPack(bytes: fixtureBytes)
        #expect(try store.feature(FeatureID("natural-earth/admin0:1159321431"))?.label == "South Africa")
        #expect(try store.feature(FeatureID("natural-earth/land/50m/2"))?.sourceRecords == [2])
        #expect(try store.feature(FeatureID("natural-earth/land/10m/2")) == nil)
        #expect(try store.feature(FeatureID("natural-earth/admin0:42")) == nil)
        #expect(try store.feature(FeatureID("someone-else/admin0:1159321431")) == nil)
        #expect(throws: CatalogError.unknownLayer("roads")) { try store.featureCount(in: "roads") }
        #expect(throws: CatalogError.indexOutOfRange(layer: "ports", index: 3)) { try store.feature(in: "ports", at: 3) }
    }

    @Test func propertiesAreTypedAndAbsentValuesStayAbsent() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let zaf = try #require(try pack.feature(FeatureID("natural-earth/admin0:1159321431")))
        #expect(zaf.localizedName("de") == "Südafrika")
        #expect(zaf.localizedName("zh-Hans") != nil)
        #expect(zaf.localizedTags.contains("zh-Hant"))
        #expect(zaf.properties["identifiers.iso3166.ISO_A3"] == .string("ZAF"))
        #expect(zaf.properties["identity.sourceID"] == .integer(1159321431))
        let anchor = try #require(zaf.labelAnchor)
        #expect(anchor.latitude.degrees < -20 && anchor.longitude.degrees > 15)
        // Russia's ISO codes exist; a -99 sentinel would be an absent key, never the string "-99".
        for feature in try pack.features(in: "admin0-countries") {
            #expect(!feature.properties.values.contains(.string("-99")), "\(feature.id)")
        }
    }

    @Test func nameIndexFindsLabelsAliasesAndLocalizedNames() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let label = try pack.features(named: "South Africa")
        #expect(label.contains { $0.layer == "admin0-countries" && $0.key == "names.label" })
        let alias = try pack.features(named: "Fort Peck Lake")
        #expect(alias.contains { $0.layer == "lakes" && $0.key == "names.variants.alias" })
        let german = try pack.features(named: "Südafrika")
        #expect(german.contains { $0.key == "names.localized.de" })
        #expect(try pack.features(named: "Atlantis").isEmpty)
    }

    @Test func nameLookupNormalizesToNFC() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let decomposed = "Su\u{0308}dafrika"   // u + combining diaeresis
        #expect(Array(decomposed.utf8) != Array("Südafrika".utf8))
        #expect(try pack.features(named: decomposed).contains { $0.key == "names.localized.de" })
    }

    @Test func nameIndexIsSortedAndEveryEntryResolves() throws {
        let pack = try NaturalEarthPack(bytes: fixtureBytes)
        let names = try pack.allNames()
        #expect(names.count == pack.manifest.nameCount)
        for (a, b) in zip(names, names.dropFirst()) {
            #expect(!Array(b.name.utf8).lexicographicallyPrecedes(Array(a.name.utf8)))
        }
        for match in names {
            let feature = try pack.feature(in: match.layer, at: match.featureIndex)
            #expect(feature.properties[match.key]?.stringValue?.precomposedStringWithCanonicalMapping == match.name)
        }
    }
}

@Suite("SC04 SHA-256")
struct SHA256Tests {
    @Test func knownAnswers() {
        #expect(SHA256.hex(Array("".utf8)[...]) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(SHA256.hex(Array("abc".utf8)[...]) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let long = Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
        #expect(SHA256.hex(long[...]) == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        let million = [UInt8](repeating: UInt8(ascii: "a"), count: 1_000_000)
        #expect(SHA256.hex(million[...]) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    @Test func sliceOffsetsDoNotMatter() {
        let bytes = Array(0..<200).map { UInt8($0) }
        #expect(SHA256.hex(bytes[37..<137]) == SHA256.hex(Array(bytes[37..<137])[...]))
    }
}
