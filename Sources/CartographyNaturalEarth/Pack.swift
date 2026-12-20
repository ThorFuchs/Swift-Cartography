// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO

/// Why a pack could not be opened or a record could not be decoded.
///
/// A pack is never repaired or partially trusted: any structural problem is an
/// error, and the caller decides whether to fall back (SC04, no silent fallback).
public enum PackError: Error, Sendable, Equatable, CustomStringConvertible {
    case notAPack
    case unsupportedFormat(major: Int, minor: Int)
    case truncated(at: Int)
    case manifest(String)
    case checksumMismatch(section: String)
    case malformed(section: String, offset: Int, reason: String)
    case invalidGeometry(layer: String, feature: Int, GeoError)

    public var description: String {
        switch self {
        case .notAPack: "not a Swift-Cartography pack (magic bytes differ)"
        case .unsupportedFormat(let major, let minor): "pack format \(major).\(minor) is not supported (decoder reads 1.x)"
        case .truncated(let at): "pack truncated at byte \(at)"
        case .manifest(let reason): "pack manifest: \(reason)"
        case .checksumMismatch(let section): "section \(section) does not match its SHA-256"
        case .malformed(let section, let offset, let reason): "section \(section) at byte \(offset): \(reason)"
        case .invalidGeometry(let layer, let feature, let error): "\(layer) feature \(feature): \(error)"
        }
    }
}

/// The shape of a layer's geometry.
public enum CatalogGeometryKind: String, Sendable, Hashable {
    case none, point, paths, polygons
}

/// One value type a layer property can hold.
public enum PropertyType: String, Sendable, Hashable {
    case string, integer, number
}

/// What the manifest says about one layer.
public struct PackLayerInfo: Sendable, Hashable {
    public let role: String
    public let namespace: String
    public let layerVersion: String
    public let geometry: CatalogGeometryKind
    /// The edge model of paths and rings; nil for point layers.
    public let edges: EdgeInterpolation?
    public let featureCount: Int
    public let vertexCount: Int
    /// Property keys in pack order with their declared types.
    public let properties: [(key: String, type: PropertyType)]
    /// SHA-256 of the source shapefile and dBASE file this layer was built from.
    public let sourceSHP: String
    public let sourceDBF: String

    public static func == (a: PackLayerInfo, b: PackLayerInfo) -> Bool {
        a.role == b.role && a.namespace == b.namespace && a.layerVersion == b.layerVersion
            && a.geometry == b.geometry && a.edges == b.edges && a.featureCount == b.featureCount
            && a.vertexCount == b.vertexCount && a.sourceSHP == b.sourceSHP && a.sourceDBF == b.sourceDBF
            && a.properties.elementsEqual(b.properties) { $0.key == $1.key && $0.type == $1.type }
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(role)
        hasher.combine(namespace)
    }
}

/// The pack's self-description (provenance, profile, layers, sections).
public struct PackManifest: Sendable {
    public let id: String
    public let profile: String
    public let detail: String
    public let coverage: String
    public let provider: String
    public let release: String
    public let sourceCommit: String
    public let license: String
    public let attribution: String
    public let worldview: String
    public let builderVersion: String
    public let layers: [PackLayerInfo]
    public let stringCount: Int
    public let nameCount: Int
    /// The manifest exactly as stored (canonical JSON).
    public let json: JSONValue
}

/// An immutable, validated Natural Earth pack (`swift-cartography/pack@1`, docs/pack-format.md).
///
/// Opening checks the header, the manifest and every section's bounds and
/// SHA-256. Features are decoded lazily from their byte offsets, so holding a
/// pack costs its bytes plus small offset tables.
public struct NaturalEarthPack: Sendable {
    public static let magic: [UInt8] = Array("SCNEPACK".utf8)
    public static let formatMajor = 1

    public let manifest: PackManifest
    let bytes: [UInt8]
    let strings: StringTable
    let layerSections: [Range<Int>]
    let layerFeatureOffsets: [[Int]]
    let names: Range<Int>

    /// Opens a pack. `verifyChecksums: false` skips the SHA-256 pass for callers
    /// that verified the whole file against a pinned receipt themselves.
    public init(bytes: [UInt8], verifyChecksums: Bool = true) throws(PackError) {
        guard bytes.count >= 16, Array(bytes[0..<8]) == Self.magic else { throw .notAPack }
        var head = ByteCursor(bytes: bytes, range: 8..<bytes.count, section: "header")
        let major = Int(try head.u16()), minor = Int(try head.u16())
        guard major == Self.formatMajor else { throw .unsupportedFormat(major: major, minor: minor) }
        let manifestLength = Int(try head.u32())
        let manifestStart = head.offset
        guard manifestStart + manifestLength <= bytes.count else { throw .truncated(at: bytes.count) }
        let json: JSONValue
        do {
            json = try JSONValue(parsing: bytes[manifestStart..<(manifestStart + manifestLength)])
        } catch {
            throw .manifest(error.description)
        }
        let body = manifestStart + manifestLength
        let manifest = try Self.readManifest(json)

        guard let sectionList = json["sections"]?.arrayValue else { throw .manifest("sections missing") }
        var sections: [String: Range<Int>] = [:]
        var expected = body
        for entry in sectionList {
            guard let name = entry["name"]?.stringValue, let offset = entry["offset"]?.integerValue,
                  let length = entry["length"]?.integerValue, let digest = entry["sha256"]?.stringValue,
                  offset >= 0, length >= 0 else { throw .manifest("section entry incomplete") }
            let range = (body + offset)..<(body + offset + length)
            guard range.lowerBound == expected else { throw .manifest("section \(name) is not contiguous") }
            guard range.upperBound <= bytes.count else { throw .truncated(at: bytes.count) }
            guard sections.updateValue(range, forKey: name) == nil else { throw .manifest("section \(name) repeated") }
            if verifyChecksums, SHA256.hex(bytes[range]) != digest { throw .checksumMismatch(section: name) }
            expected = range.upperBound
        }
        guard expected == bytes.count else { throw .malformed(section: "file", offset: expected, reason: "trailing bytes") }

        guard let stringRange = sections["strings"] else { throw .manifest("strings section missing") }
        let strings = try StringTable(bytes: bytes, range: stringRange)
        guard strings.count == manifest.stringCount else { throw .manifest("string count differs from manifest") }

        var layerSections: [Range<Int>] = []
        var offsets: [[Int]] = []
        for layer in manifest.layers {
            guard let range = sections["layer:\(layer.role)"] else { throw .manifest("section layer:\(layer.role) missing") }
            var cursor = ByteCursor(bytes: bytes, range: range, section: "layer:\(layer.role)")
            let count = Int(try cursor.u32())
            guard count == layer.featureCount else { throw .manifest("\(layer.role) feature count differs") }
            var table: [Int] = []
            table.reserveCapacity(count + 1)
            var previous = 4 + 4 * (count + 1)
            for _ in 0...count {
                let value = Int(try cursor.u32())
                guard value >= previous, range.lowerBound + value <= range.upperBound else {
                    throw .malformed(section: "layer:\(layer.role)", offset: cursor.offset, reason: "feature offsets not ascending")
                }
                table.append(range.lowerBound + value)
                previous = value
            }
            guard table.last == range.upperBound else {
                throw .malformed(section: "layer:\(layer.role)", offset: range.upperBound, reason: "feature table does not cover the section")
            }
            layerSections.append(range)
            offsets.append(table)
        }
        guard let nameRange = sections["names"] else { throw .manifest("names section missing") }
        var nameCursor = ByteCursor(bytes: bytes, range: nameRange, section: "names")
        let nameCount = Int(try nameCursor.u32())
        guard nameCount == manifest.nameCount, nameRange.count == 4 + 16 * nameCount else {
            throw .malformed(section: "names", offset: nameRange.lowerBound, reason: "entry count and length disagree")
        }

        self.manifest = manifest
        self.bytes = bytes
        self.strings = strings
        self.layerSections = layerSections
        self.layerFeatureOffsets = offsets
        self.names = (nameRange.lowerBound + 4)..<nameRange.upperBound
    }

    /// The SHA-256 of the whole pack file (compare with the pinned receipt).
    public var sha256: String { SHA256.hex(bytes[...]) }
    public var byteCount: Int { bytes.count }

    private static func readManifest(_ json: JSONValue) throws(PackError) -> PackManifest {
        func text(_ key: String, in value: JSONValue = json) throws(PackError) -> String {
            guard let s = value[key]?.stringValue else { throw .manifest("\(key) missing") }
            return s
        }
        func int(_ key: String, in value: JSONValue = json) throws(PackError) -> Int {
            guard let n = value[key]?.integerValue else { throw .manifest("\(key) missing") }
            return n
        }
        guard try text("format") == "swift-cartography/pack@1" else { throw .manifest("format is not swift-cartography/pack@1") }
        guard let layerList = json["layers"]?.arrayValue, let builder = json["builder"] else { throw .manifest("layers missing") }
        var layers: [PackLayerInfo] = []
        var roles = Set<String>()
        for entry in layerList {
            let role = try text("role", in: entry)
            guard roles.insert(role).inserted else { throw .manifest("layer \(role) repeated") }
            guard let geometry = CatalogGeometryKind(rawValue: try text("geometry", in: entry)) else {
                throw .manifest("\(role): unknown geometry")
            }
            let edgeName = try text("edges", in: entry)
            let edges = EdgeInterpolation(rawValue: edgeName)
            guard geometry == .point ? edgeName == "none" : edges != nil else {
                throw .manifest("\(role): edge model \(edgeName) not admitted for \(geometry.rawValue)")
            }
            var properties: [(key: String, type: PropertyType)] = []
            for p in entry["properties"]?.arrayValue ?? [] {
                guard let t = PropertyType(rawValue: try text("type", in: p)) else { throw .manifest("\(role): unknown property type") }
                properties.append((try text("key", in: p), t))
            }
            guard properties.count <= Int(UInt16.max), let source = entry["source"] else { throw .manifest("\(role): source missing") }
            layers.append(PackLayerInfo(
                role: role, namespace: try text("namespace", in: entry), layerVersion: try text("layerVersion", in: entry),
                geometry: geometry, edges: edges, featureCount: try int("features", in: entry),
                vertexCount: try int("vertices", in: entry), properties: properties,
                sourceSHP: try text("shp", in: source), sourceDBF: try text("dbf", in: source)))
        }
        return PackManifest(
            id: try text("id"), profile: try text("profile"), detail: try text("detail"), coverage: try text("coverage"),
            provider: try text("provider"), release: try text("release"), sourceCommit: try text("sourceCommit"),
            license: try text("license"), attribution: try text("attribution"), worldview: try text("worldview"),
            builderVersion: try text("version", in: builder), layers: layers,
            stringCount: try int("strings"), nameCount: try int("names"), json: json)
    }
}

// MARK: - Byte access

/// Little-endian reads with bounds checks; every read names its section on failure.
struct ByteCursor {
    let bytes: [UInt8]
    let range: Range<Int>
    let section: String
    var offset: Int

    init(bytes: [UInt8], range: Range<Int>, section: String) {
        self.bytes = bytes
        self.range = range
        self.section = section
        self.offset = range.lowerBound
    }

    @inline(__always) private mutating func take(_ n: Int) throws(PackError) -> Int {
        guard offset + n <= range.upperBound else {
            throw .malformed(section: section, offset: offset, reason: "read past the end of the section")
        }
        defer { offset += n }
        return offset
    }

    mutating func u8() throws(PackError) -> UInt8 { bytes[try take(1)] }

    mutating func u16() throws(PackError) -> UInt16 {
        let p = try take(2)
        return UInt16(bytes[p]) | UInt16(bytes[p + 1]) << 8
    }

    mutating func u32() throws(PackError) -> UInt32 {
        let p = try take(4)
        return UInt32(bytes[p]) | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2]) << 16 | UInt32(bytes[p + 3]) << 24
    }

    mutating func u64() throws(PackError) -> UInt64 {
        let p = try take(8)
        var v: UInt64 = 0
        for i in (0..<8).reversed() { v = v << 8 | UInt64(bytes[p + i]) }
        return v
    }

    mutating func i64() throws(PackError) -> Int64 { Int64(bitPattern: try u64()) }
    mutating func f64() throws(PackError) -> Double { Double(bitPattern: try u64()) }

    func fail(_ reason: String) -> PackError { .malformed(section: section, offset: offset, reason: reason) }
}

/// The deduplicated UTF-8 string table, sorted by bytes.
struct StringTable: Sendable {
    let offsets: [Int]
    let base: Int
    var count: Int { offsets.count - 1 }

    init(bytes: [UInt8], range: Range<Int>) throws(PackError) {
        var cursor = ByteCursor(bytes: bytes, range: range, section: "strings")
        let count = Int(try cursor.u32())
        var offsets: [Int] = []
        offsets.reserveCapacity(count + 1)
        for _ in 0...count { offsets.append(Int(try cursor.u32())) }
        base = cursor.offset
        guard offsets.first == 0, offsets.last == range.upperBound - base,
              zip(offsets, offsets.dropFirst()).allSatisfy({ $0 <= $1 }) else {
            throw .malformed(section: "strings", offset: range.lowerBound, reason: "string offsets not ascending")
        }
        self.offsets = offsets
    }

    func range(_ index: Int) -> Range<Int>? {
        guard index >= 0, index < count else { return nil }
        return (base + offsets[index])..<(base + offsets[index + 1])
    }
}

extension NaturalEarthPack {
    func string(_ index: UInt32) throws(PackError) -> String {
        guard let r = strings.range(Int(index)) else {
            throw .malformed(section: "strings", offset: 0, reason: "string index \(index) out of range")
        }
        guard let s = String(validating: bytes[r], as: UTF8.self) else {
            throw .malformed(section: "strings", offset: r.lowerBound, reason: "invalid UTF-8")
        }
        return s
    }

    /// Byte-wise comparison of a stored string with a query (the table's sort order).
    func compare(stringAt index: UInt32, with query: [UInt8]) -> Int {
        guard let r = strings.range(Int(index)) else { return 0 }
        var i = r.lowerBound, j = 0
        while i < r.upperBound, j < query.count {
            if bytes[i] != query[j] { return bytes[i] < query[j] ? -1 : 1 }
            i += 1
            j += 1
        }
        let a = r.upperBound - r.lowerBound, b = query.count
        return a == b ? 0 : (a < b ? -1 : 1)
    }
}
