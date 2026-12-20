// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import Foundation

/// Read-only, provider-neutral access to catalog features.
///
/// The Natural Earth pack is one implementation; a host can supply its own
/// geography through the same interface without linking any data product.
public protocol FeatureStore: Sendable {
    /// Layer roles in store order.
    var layerRoles: [String] { get }
    /// The number of features in a layer.
    func featureCount(in layer: String) throws(CatalogError) -> Int
    /// The feature at `index` (store order) of a layer.
    func feature(in layer: String, at index: Int) throws(CatalogError) -> CatalogFeature
    /// Every feature of a layer in store order.
    func features(in layer: String) throws(CatalogError) -> [CatalogFeature]
    /// The feature with this identity, or nil when the store has none.
    func feature(_ id: FeatureID) throws(CatalogError) -> CatalogFeature?
    /// Exact name lookup after Unicode NFC normalization (case and diacritics preserved).
    func features(named name: String) throws(CatalogError) -> [NameMatch]
}

extension FeatureStore {
    /// Every feature of a layer, read one by one through ``feature(in:at:)``.
    public func features(in layer: String) throws(CatalogError) -> [CatalogFeature] {
        var out: [CatalogFeature] = []
        for i in 0..<(try featureCount(in: layer)) { out.append(try feature(in: layer, at: i)) }
        return out
    }
}

/// Catalog errors: an unknown layer is a caller error, a pack error is a data error.
public enum CatalogError: Error, Sendable, Equatable, CustomStringConvertible {
    case unknownLayer(String)
    case indexOutOfRange(layer: String, index: Int)
    case pack(PackError)

    public var description: String {
        switch self {
        case .unknownLayer(let role): "no layer \(role)"
        case .indexOutOfRange(let layer, let index): "\(layer) has no feature \(index)"
        case .pack(let error): error.description
        }
    }
}

extension NaturalEarthPack: FeatureStore {
    public var layerRoles: [String] { manifest.layers.map(\.role) }

    func layerIndex(_ role: String) throws(CatalogError) -> Int {
        guard let i = manifest.layers.firstIndex(where: { $0.role == role }) else { throw .unknownLayer(role) }
        return i
    }

    public func featureCount(in layer: String) throws(CatalogError) -> Int {
        manifest.layers[try layerIndex(layer)].featureCount
    }

    public func feature(in layer: String, at index: Int) throws(CatalogError) -> CatalogFeature {
        let li = try layerIndex(layer)
        guard index >= 0, index < manifest.layers[li].featureCount else { throw .indexOutOfRange(layer: layer, index: index) }
        do {
            return try decodeFeature(layer: li, index: index)
        } catch {
            throw .pack(error)
        }
    }

    /// Every feature of a layer in pack order.
    public func features(in layer: String) throws(CatalogError) -> [CatalogFeature] {
        let li = try layerIndex(layer)
        var out: [CatalogFeature] = []
        out.reserveCapacity(manifest.layers[li].featureCount)
        do {
            for i in 0..<manifest.layers[li].featureCount { out.append(try decodeFeature(layer: li, index: i)) }
        } catch {
            throw .pack(error)
        }
        return out
    }

    public func feature(_ id: FeatureID) throws(CatalogError) -> CatalogFeature? {
        // `<namespace>:<sourceID>`: layers with source IDs are sorted by ID, so binary search.
        // `<namespace>/<detail>/<record>`: geometry-only layers are sorted by record.
        for (li, layer) in manifest.layers.enumerated() {
            let raw = id.rawValue
            let target: Int64
            let bySourceID: Bool
            if raw.hasPrefix(layer.namespace + ":"), let v = Int64(raw.dropFirst(layer.namespace.count + 1)) {
                target = v
                bySourceID = true
            } else if raw.hasPrefix(layer.namespace + "/" + manifest.detail + "/"),
                      let v = Int64(raw.dropFirst(layer.namespace.count + manifest.detail.count + 2)) {
                target = v
                bySourceID = false
            } else {
                continue
            }
            do {
                var low = 0, high = layer.featureCount - 1
                while low <= high {
                    let mid = (low + high) / 2
                    let key = try sortKey(layer: li, index: mid, bySourceID: bySourceID)
                    if key == target { return try decodeFeature(layer: li, index: mid) }
                    if key < target { low = mid + 1 } else { high = mid - 1 }
                }
            } catch {
                throw .pack(error)
            }
            return nil
        }
        return nil
    }

    public func features(named name: String) throws(CatalogError) -> [NameMatch] {
        let query = Array(name.precomposedStringWithCanonicalMapping.utf8)
        let count = names.count / 16
        do {
            var low = 0, high = count
            while low < high {   // first entry whose name >= query
                let mid = (low + high) / 2
                if compare(stringAt: try nameEntry(mid).name, with: query) < 0 { low = mid + 1 } else { high = mid }
            }
            var out: [NameMatch] = []
            var i = low
            while i < count {
                let entry = try nameEntry(i)
                guard compare(stringAt: entry.name, with: query) == 0 else { break }
                out.append(try nameMatch(entry))
                i += 1
            }
            return out
        } catch {
            throw .pack(error)
        }
    }

    /// Every name-index entry in index order (sorted by UTF-8 bytes of the NFC name).
    public func allNames() throws(CatalogError) -> [NameMatch] {
        do {
            return try (0..<(names.count / 16)).map { (i: Int) throws(PackError) -> NameMatch in try nameMatch(try nameEntry(i)) }
        } catch {
            throw .pack(error)
        }
    }

    struct NameEntry { let name: UInt32; let layer: Int; let feature: Int; let key: UInt32 }

    func nameEntry(_ i: Int) throws(PackError) -> NameEntry {
        var c = ByteCursor(bytes: bytes, range: (names.lowerBound + 16 * i)..<(names.lowerBound + 16 * i + 16), section: "names")
        let name = try c.u32()
        let layer = Int(try c.u16())
        _ = try c.u16()
        let feature = Int(try c.u32())
        let key = try c.u32()
        guard layer < manifest.layers.count, feature < manifest.layers[layer].featureCount else {
            throw c.fail("name entry \(i) points outside the pack")
        }
        return NameEntry(name: name, layer: layer, feature: feature, key: key)
    }

    func nameMatch(_ e: NameEntry) throws(PackError) -> NameMatch {
        NameMatch(name: try string(e.name), key: try string(e.key), layer: manifest.layers[e.layer].role, featureIndex: e.feature)
    }

    func sortKey(layer li: Int, index: Int, bySourceID: Bool) throws(PackError) -> Int64 {
        var c = ByteCursor(bytes: bytes, range: layerFeatureOffsets[li][index]..<layerFeatureOffsets[li][index + 1],
                           section: "layer:\(manifest.layers[li].role)")
        _ = try c.u8()
        let flags = try c.u8()
        _ = try c.u16()
        if bySourceID {
            guard flags & 1 == 1 else { throw c.fail("feature without source ID in an identified layer") }
            return try c.i64()
        }
        if flags & 1 == 1 { _ = try c.i64() }
        _ = try c.u32()
        guard try c.u32() >= 1 else { throw c.fail("feature without source record") }
        return Int64(try c.u32())
    }

    func decodeFeature(layer li: Int, index: Int) throws(PackError) -> CatalogFeature {
        let info = manifest.layers[li]
        var c = ByteCursor(bytes: bytes, range: layerFeatureOffsets[li][index]..<layerFeatureOffsets[li][index + 1],
                           section: "layer:\(info.role)")
        let kindCode = try c.u8()
        let flags = try c.u8()
        let propertyCount = Int(try c.u16())
        guard flags & ~1 == 0 else { throw c.fail("unknown feature flags \(flags)") }
        let sourceID: Int64? = flags & 1 == 1 ? try c.i64() : nil
        let id = FeatureID(try string(try c.u32()))
        let recordCount = Int(try c.u32())
        guard recordCount >= 1, recordCount <= 1 << 20 else { throw c.fail("source record count \(recordCount)") }
        var records: [Int] = []
        records.reserveCapacity(recordCount)
        for _ in 0..<recordCount { records.append(Int(try c.u32())) }
        var properties: [String: PropertyValue] = [:]
        properties.reserveCapacity(propertyCount)
        var lastKey = -1
        for _ in 0..<propertyCount {
            let k = Int(try c.u16())
            guard k > lastKey, k < info.properties.count else { throw c.fail("property keys not ascending") }
            lastKey = k
            let value: PropertyValue = switch info.properties[k].type {
            case .string: .string(try string(try c.u32()))
            case .integer: .integer(try c.i64())
            case .number: .number(try c.f64())
            }
            properties[info.properties[k].key] = value
        }
        // Phase 1 reads raw numbers (pack errors); phase 2 validates them (geometry errors).
        let raw = try readGeometry(&c, kind: kindCode, layer: info)
        guard c.offset == c.range.upperBound else { throw c.fail("feature has trailing bytes") }
        var classes: [String?] = []
        if case .paths(let parts) = raw {
            for part in parts { classes.append(part.featureClass == .max ? nil : try string(part.featureClass)) }
        }
        let geometry: CatalogGeometry
        do throws(GeoError) {
            geometry = try raw.validated(edges: info.edges, classes: classes)
        } catch {
            throw .invalidGeometry(layer: info.role, feature: index, error)
        }
        return CatalogFeature(id: id, layer: info.role, index: index, sourceID: sourceID, sourceRecords: records,
                              properties: properties, geometry: geometry)
    }

    private func readGeometry(_ c: inout ByteCursor, kind: UInt8, layer: PackLayerInfo) throws(PackError) -> RawGeometry {
        let expected: CatalogGeometryKind = switch kind {
        case 1: .point
        case 2: .paths
        case 3: .polygons
        default: .none
        }
        guard expected != .none, expected == layer.geometry else { throw c.fail("geometry kind \(kind) in a \(layer.geometry) layer") }
        func count(_ c: inout ByteCursor, unit: Int) throws(PackError) -> Int {
            let n = Int(try c.u32())
            guard n * unit <= c.range.upperBound - c.offset else { throw c.fail("count \(n) exceeds the remaining bytes") }
            return n
        }
        func chain(_ c: inout ByteCursor) throws(PackError) -> [(Double, Double)] {
            let n = try count(&c, unit: 16)
            var out: [(Double, Double)] = []
            out.reserveCapacity(n)
            for _ in 0..<n { out.append((try c.f64(), try c.f64())) }
            return out
        }
        switch expected {
        case .point:
            return .point(try c.f64(), try c.f64())
        case .paths:
            let parts = try count(&c, unit: 8)
            var out: [RawGeometry.Part] = []
            out.reserveCapacity(parts)
            for _ in 0..<parts { out.append(RawGeometry.Part(featureClass: try c.u32(), vertices: try chain(&c))) }
            return .paths(out)
        default:
            let polygons = try count(&c, unit: 4)
            var out: [[[(Double, Double)]]] = []
            out.reserveCapacity(polygons)
            for _ in 0..<polygons {
                let rings = try count(&c, unit: 4)
                var poly: [[(Double, Double)]] = []
                for _ in 0..<rings { poly.append(try chain(&c)) }
                out.append(poly)
            }
            return .polygons(out)
        }
    }
}

/// Geometry as stored, before CartographyCore validation.
enum RawGeometry {
    struct Part { let featureClass: UInt32; let vertices: [(Double, Double)] }
    case point(Double, Double)
    case paths([Part])
    case polygons([[[(Double, Double)]]])

    func validated(edges: EdgeInterpolation?, classes: [String?]) throws(GeoError) -> CatalogGeometry {
        func coordinates(_ chain: [(Double, Double)]) throws(GeoError) -> [GeoCoordinate] {
            var out: [GeoCoordinate] = []
            out.reserveCapacity(chain.count)
            for (lon, lat) in chain { out.append(try GeoCoordinate(longitude: lon, latitude: lat)) }
            return out
        }
        if case .point(let lon, let lat) = self {
            return .point(GeoPoint(try GeoCoordinate(longitude: lon, latitude: lat)))
        }
        guard let edges else { throw .mixedEdgeInterpolation }
        switch self {
        case .point(let lon, let lat):
            return .point(GeoPoint(try GeoCoordinate(longitude: lon, latitude: lat)))
        case .paths(let parts):
            guard !parts.isEmpty else { throw .emptyParts }
            var out: [CatalogPathPart] = []
            for (i, part) in parts.enumerated() {
                out.append(CatalogPathPart(path: try GeoPath(try coordinates(part.vertices), edges: edges), featureClass: classes[i]))
            }
            return .paths(out)
        case .polygons(let polygons):
            var out: [GeoPolygon] = []
            for rings in polygons {
                guard !rings.isEmpty else { throw .emptyParts }
                var decoded: [GeoRing] = []
                for ring in rings { decoded.append(try GeoRing(try coordinates(ring), edges: edges)) }
                out.append(try GeoPolygon(shell: decoded[0], holes: Array(decoded.dropFirst())))
            }
            return .place(try Place(polygons: out))
        }
    }
}
