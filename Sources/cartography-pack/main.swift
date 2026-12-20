// SPDX-License-Identifier: Apache-2.0
//
// cartography-pack: verifies a compiled Natural Earth pack and measures its load cost.
//
//   cartography-pack verify <pack.scpack> [--receipt <receipt.json>]
//
// verify opens the pack (header, manifest, section SHA-256), decodes and validates
// every feature of every layer with the CartographyCore constructors, resolves every
// name-index entry and every identity, and compares counts, vertices, bytes and the
// file SHA-256 with the receipt written by Tools/NaturalEarthPack/build_pack.py.
// It prints one JSON object with the measurements and exits non-zero on any mismatch.
import CartographyCore
import CartographyIO
import CartographyNaturalEarth
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

func peakResidentBytes() -> Int {
    var usage = rusage()
    #if canImport(Darwin)
    getrusage(RUSAGE_SELF, &usage)
    return Int(usage.ru_maxrss)          // bytes on Darwin
    #else
    getrusage(RUSAGE_SELF.rawValue, &usage)
    return Int(usage.ru_maxrss) * 1024   // kilobytes on Linux
    #endif
}

func seconds(_ body: () throws -> Void) rethrows -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    try body()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
}

struct Failure: Error, CustomStringConvertible { let description: String }

/// Even-odd; the first hole vertex not on the shell decides (holes may touch their shell).
func holeInside(_ hole: [(Double, Double)], _ shell: [(Double, Double)]) -> Bool {
    for (x, y) in hole.dropLast() {
        var inside = false, onRing = false
        var j = shell.count - 1
        for i in 0..<shell.count {
            let (xi, yi) = shell[i], (xj, yj) = shell[j]
            if xi == x && yi == y { onRing = true; break }
            if (yi > y) != (yj > y) {
                let xc = (xj - xi) * (y - yi) / (yj - yi) + xi
                if xc == x { onRing = true; break }
                if x < xc { inside.toggle() }
            }
            j = i
        }
        if !onRing { return inside }
    }
    return false
}

func topologyKindName(_ kind: TopologyIssue.Kind) -> String {
    switch kind {
    case .selfIntersection: "selfIntersection"
    case .ringsCross: "ringsCross"
    case .holeOutsideShell: "holeOutsideShell"
    case .holesNested: "holesNested"
    case .polygonsOverlap: "polygonsOverlap"
    }
}

func verify(packPath: String, receiptPath: String?, topologyPath: String?, writeTopology: String?) throws -> [String: Any] {
    var problems: [String] = []
    let rssBefore = peakResidentBytes()
    var bytes: [UInt8] = []
    let readTime = try seconds {
        bytes = [UInt8](try Data(contentsOf: URL(fileURLWithPath: packPath)))
    }
    var opened: NaturalEarthPack?
    let openTime = try seconds { opened = try NaturalEarthPack(bytes: bytes, verifyChecksums: true) }
    let pack = opened!
    var openUncheckedTime = 0.0
    openUncheckedTime = try seconds { _ = try NaturalEarthPack(bytes: bytes, verifyChecksums: false) }

    var featureTotal = 0, vertexTotal = 0, holesChecked = 0
    var perLayer: [[String: Any]] = []
    var topology: [String: Any] = [:]
    var topologyTime = 0.0
    var decodeTime = 0.0
    var ids: [FeatureID] = []
    for info in pack.manifest.layers {
        var features: [CatalogFeature] = []
        decodeTime += try seconds { features = try pack.features(in: info.role) }
        let vertices = features.reduce(0) { $0 + $1.geometry.vertexCount }
        if features.count != info.featureCount { problems.append("\(info.role): \(features.count) features, manifest \(info.featureCount)") }
        if vertices != info.vertexCount { problems.append("\(info.role): \(vertices) vertices, manifest \(info.vertexCount)") }
        if Set(features.map(\.id)).count != features.count { problems.append("\(info.role): identities not unique") }
        // Every hole lies inside its own shell (planar test in source longitude/latitude, as the builder assigns them).
        for f in features {
            guard case .place(let place) = f.geometry else { continue }
            for polygon in place.polygons {
                let shell = polygon.rings[0].vertices.map { ($0.longitude.degrees, $0.latitude.degrees) }
                for hole in polygon.rings.dropFirst() {
                    holesChecked += 1
                    if !holeInside(hole.vertices.map { ($0.longitude.degrees, $0.latitude.degrees) }, shell) {
                        problems.append("\(f.id): a hole lies outside its shell")
                    }
                }
            }
        }
        // Topology audit (simple rings, nesting): reported, not repaired.
        var byKind: [String: Int] = [:], defective: [String: [String]] = [:], areal = 0
        topologyTime += seconds {
            for f in features {
                guard case .place(let place) = f.geometry else { continue }
                areal += 1
                let issues = place.topologyIssues()
                if issues.isEmpty { continue }
                defective[f.id.rawValue] = issues.map(\.description)
                for issue in issues { byKind[topologyKindName(issue.kind), default: 0] += 1 }
            }
        }
        if areal > 0 {
            topology[info.role] = ["arealFeatures": areal, "defectiveFeatures": defective, "issues": byKind]
        }
        featureTotal += features.count
        vertexTotal += vertices
        ids += features.map(\.id)
        perLayer.append(["role": info.role, "features": features.count, "vertices": vertices])
    }
    var lookupTime = 0.0
    lookupTime = try seconds {
        for id in ids where try pack.feature(id)?.id != id { problems.append("identity lookup failed for \(id)") }
    }
    var names: [NameMatch] = []
    var nameTime = 0.0
    nameTime = try seconds {
        names = try pack.allNames()
        for match in names.prefix(2000) where try !pack.features(named: match.name).contains(match) {
            problems.append("name lookup failed for \(match.name)")
        }
    }
    for match in names {
        let feature = try pack.feature(in: match.layer, at: match.featureIndex)
        if feature.properties[match.key]?.stringValue?.precomposedStringWithCanonicalMapping != match.name {
            problems.append("name entry \(match.name) does not match \(match.layer)[\(match.featureIndex)].\(match.key)")
            break
        }
    }
    // Known source defects are recorded per pack; a new or vanished one fails verification.
    let findings: [String: Any] = ["schema": "swift-cartography/topology-findings@1", "pack": pack.manifest.id,
                                   "rules": "TopologyIssue (CartographyCore): simple rings, rings meet only at points, holes inside shells, polygons disjoint",
                                   "layers": topology]
    let findingsData = try JSONSerialization.data(withJSONObject: findings, options: [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]) + Data("\n".utf8)
    if let writeTopology { try findingsData.write(to: URL(fileURLWithPath: writeTopology)) }
    if let topologyPath {
        let expected = try Data(contentsOf: URL(fileURLWithPath: topologyPath))
        if expected != findingsData { problems.append("topology findings differ from \(topologyPath); rerun with --write-topology and review the diff") }
    }
    let digest = pack.sha256
    if let receiptPath {
        let receipt = try JSONValue(parsing: [UInt8](try Data(contentsOf: URL(fileURLWithPath: receiptPath))))
        if receipt["sha256"]?.stringValue != digest { problems.append("file SHA-256 differs from receipt") }
        if receipt["bytes"]?.integerValue != bytes.count { problems.append("byte count differs from receipt") }
        if receipt["id"]?.stringValue != pack.manifest.id { problems.append("pack id differs from receipt") }
        for layer in receipt["layers"]?.arrayValue ?? [] {
            guard let role = layer["role"]?.stringValue,
                  let info = pack.manifest.layers.first(where: { $0.role == role }) else {
                problems.append("receipt layer missing in pack"); continue
            }
            if layer["features"]?.integerValue != info.featureCount { problems.append("\(role): feature count differs from receipt") }
            if (layer["vertices"]?.integerValue ?? 0) != info.vertexCount { problems.append("\(role): vertex count differs from receipt") }
        }
    }
    let result: [String: Any] = [
        "pack": pack.manifest.id, "bytes": bytes.count, "sha256": digest,
        "features": featureTotal, "vertices": vertexTotal, "holesChecked": holesChecked, "topology": topology, "nameEntries": names.count, "layers": perLayer,
        "seconds": ["read": readTime, "openVerified": openTime, "openUnverified": openUncheckedTime,
                    "decodeAll": decodeTime, "topology": topologyTime, "identityLookups": lookupTime, "nameIndex": nameTime],
        "peakResidentBytes": peakResidentBytes(), "peakResidentBytesBeforeRead": rssBefore,
        "problems": problems,
    ]
    if !problems.isEmpty { throw Failure(description: String(data: try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]), encoding: .utf8)!) }
    return result
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.first == "verify", arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: cartography-pack verify <pack.scpack> [--receipt <receipt.json>] [--topology <findings.json>] [--write-topology <findings.json>]\n".utf8))
    exit(64)
}
func option(_ name: String) -> String? {
    guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
    return arguments[i + 1]
}
do {
    let result = try verify(packPath: arguments[1], receiptPath: option("--receipt"),
                            topologyPath: option("--topology"), writeTopology: option("--write-topology"))
    let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted])
    print(String(data: data, encoding: .utf8)!)
} catch {
    FileHandle.standardError.write(Data("verify failed: \(error)\n".utf8))
    exit(1)
}
