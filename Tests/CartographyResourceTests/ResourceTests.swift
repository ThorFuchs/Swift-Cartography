// SPDX-License-Identifier: Apache-2.0
import CartographyDetail
import CartographyStandard
import Foundation
import Testing

let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// SC07: the bundled packs open, match their pins and the committed receipts, and differ only in detail.
@Suite("SC07 bundled packs")
struct ResourceTests {
    static func receipt(_ id: String) throws -> [String: Any] {
        let url = repository.appendingPathComponent("Data/PackManifests/\(id).json")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }

    @Test func standardMatchesItsPinAndReceipt() throws {
        let pack = try CartographyStandard.pack()
        let receipt = try Self.receipt(CartographyStandard.packID)
        #expect(pack.manifest.id == "natural-earth-v5.1.2-standard-50m-r2")
        #expect(pack.manifest.profile == "standard" && pack.manifest.detail == "50m")
        #expect(receipt["sha256"] as? String == CartographyStandard.packSHA256)
        #expect(receipt["bytes"] as? Int == CartographyStandard.packByteCount)
        // The receipt in the bundle is the committed receipt.
        let bundled = try Data(contentsOf: try #require(CartographyStandard.receiptURL))
        #expect(bundled == (try Data(contentsOf: repository.appendingPathComponent("Data/PackManifests/\(CartographyStandard.packID).json"))))
    }

    @Test func detailMatchesItsPinAndReceipt() throws {
        let pack = try CartographyDetail.pack()
        let receipt = try Self.receipt(CartographyDetail.packID)
        #expect(pack.manifest.id == "natural-earth-v5.1.2-detail-10m-r2")
        #expect(pack.manifest.profile == "detail" && pack.manifest.detail == "10m")
        #expect(receipt["sha256"] as? String == CartographyDetail.packSHA256)
        #expect(receipt["bytes"] as? Int == CartographyDetail.packByteCount)
    }

    @Test func bothProfilesShareRolesAndSchema() throws {
        let s = try CartographyStandard.pack(), d = try CartographyDetail.pack()
        #expect(s.manifest.layers.map(\.role) == d.manifest.layers.map(\.role))
        #expect(s.layerRoles.count == 11)
        // Same roles, namespaces and geometry; the property sets differ only where the
        // Natural Earth scales themselves differ (one alias field each way).
        var onlyStandard: [String] = [], onlyDetail: [String] = []
        for (a, b) in zip(s.manifest.layers, d.manifest.layers) {
            #expect(a.namespace == b.namespace && a.geometry == b.geometry && a.edges == b.edges, "\(a.role)")
            let ka = Set(a.properties.map(\.key)), kb = Set(b.properties.map(\.key))
            onlyStandard += ka.subtracting(kb).map { "\(a.role) \($0)" }
            onlyDetail += kb.subtracting(ka).map { "\(a.role) \($0)" }
        }
        // Boundary lines carry far fewer attributes at 1:50m (no left/right relations).
        let boundary = { (k: String) in k.hasPrefix("admin0-boundary-lines ") || k.hasPrefix("admin0-disputed-boundary-lines ") }
        #expect(onlyStandard.filter { !boundary($0) } == ["lakes names.variants.alias"])
        #expect(onlyStandard.filter(boundary) == ["admin0-disputed-boundary-lines relations.names.BRK_NAME"])
        #expect(onlyDetail.filter { !boundary($0) } == ["populated-places names.variants.LABEL"])
        #expect(onlyDetail.contains("admin0-boundary-lines relations.ADM0_A3_L"))
    }

    @Test func aTamperedPackIsRejected() throws {
        let url = try #require(CartographyStandard.packURL)
        var bytes = [UInt8](try Data(contentsOf: url))
        bytes[bytes.count / 2] ^= 0x01
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("tampered-\(UUID().uuidString).scpack")
        try Data(bytes).write(to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        #expect(throws: PinnedPackError.self) {
            try NaturalEarthPack.openPinned(url: copy, file: "tampered", id: CartographyStandard.packID,
                                            byteCount: CartographyStandard.packByteCount, sha256: CartographyStandard.packSHA256)
        }
        #expect(throws: PinnedPackError.missingResource("absent")) {
            try NaturalEarthPack.openPinned(url: nil, file: "absent", id: "x", byteCount: 0, sha256: "")
        }
    }
}
