// SPDX-License-Identifier: Apache-2.0
import CartographyCore

/// A decoded GeoJSON document (RFC 7946).
public struct GeoJSONDocument: Sendable {
    /// The document's top-level object.
    public enum Content: Sendable {
        case geometry(GeoGeometry)
        case feature(GeoJSONFeature)
        case featureCollection([GeoJSONFeature])
    }

    public let content: Content
    /// The `bbox` member of the top-level object, if present (validated, not recomputed).
    public let bbox: [Double]?
    /// Everything the decoder accepted but changed or wants the caller to know.
    public let diagnostics: [GeoJSONDiagnostic]
}

/// A GeoJSON Feature. `geometry == nil` is an absent (null) geometry, which
/// differs from an empty one.
public struct GeoJSONFeature: Sendable {
    /// A feature `id`: a string or an exact JSON number.
    public enum ID: Sendable, Equatable {
        case string(String)
        case number(JSONNumber)
    }

    public var id: ID?
    public var geometry: GeoGeometry?
    /// The `properties` member: an object, or `nil` for JSON null.
    public var properties: JSONValue?

    /// A feature; `geometry == nil` writes `"geometry": null`.
    public init(id: ID? = nil, geometry: GeoGeometry?, properties: JSONValue? = nil) {
        self.id = id
        self.geometry = geometry
        self.properties = properties
    }
}

/// Something the decoder accepted but reports (never a silent change).
public struct GeoJSONDiagnostic: Sendable, Equatable, CustomStringConvertible {
    /// What the decoder did or noticed.
    public enum Kind: Sendable, Equatable {
        /// A third (altitude) or further position element was dropped.
        case altitudeDropped
        /// A ring was reversed to the interior-left convention.
        case ringReversed
        /// A coordinate-linear edge spans more than 180° of longitude: it runs
        /// the long way round, which usually means an uncut antimeridian crossing.
        case edgeSpansOver180Longitude
        /// An areal geometry has a topology defect, accepted under ``GeoJSONDecoder/TopologyPolicy/report``.
        case invalidTopology(TopologyIssue)
    }

    public let kind: Kind
    /// JSON Pointer (RFC 6901) of the position, ring or edge concerned.
    public let path: String

    public var description: String { "\(kind) at \(path)" }
}

/// Why a GeoJSON document was rejected.
public struct GeoJSONError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The cause of the rejection.
    public enum Reason: Sendable, Equatable {
        case syntax(JSONSyntaxError)
        case geometry(GeoError)
        case missingMember(String)
        case wrongType(expected: String)
        case unknownType(String)
        case invalidPosition
        case altitudeNotAllowed
        case unsupportedCRS
        case invalidBBox
        case orientationNotAllowed
        case notRepresentable(String)
        case invalidOptions(String)
    }

    public let reason: Reason
    /// JSON Pointer (RFC 6901) of the offending value.
    public let path: String

    public var description: String { "\(path.isEmpty ? "/" : path): \(reason)" }
}

/// Reads RFC 7946 GeoJSON into validated `GeoGeometry`.
///
/// Positions are longitude, latitude (degrees on WGS 84) and are rejected,
/// never wrapped or clamped, when out of range. Ring roles come from array
/// position (first ring is the shell). Nothing is repaired; every accepted
/// change is listed in `GeoJSONDocument.diagnostics`.
public struct GeoJSONDecoder: Sendable {
    /// What to do with positions that carry altitude.
    public enum AltitudePolicy: Sendable, Equatable {
        /// Drop altitude and report `.altitudeDropped` (default).
        case drop
        /// Reject positions with more than two elements.
        case reject
    }

    /// How ring winding is treated.
    public enum WindingPolicy: Sendable, Equatable {
        /// RFC 7946 §3.1.6: accept either winding and orient each
        /// coordinate-linear ring by its role, reporting reversals (default).
        case orientByRole
        /// Reject rings that are not RFC 7946 wound (shell CCW, holes CW).
        case requireRFC7946
        /// Rings already have their interior on the left; keep them as given.
        /// Required for great-circle edges, where winding defines the region.
        case interiorLeft
        /// Rings have their interior on the right (D3-Geo convention); reverse all.
        case interiorRight
    }

    /// What to do with self-intersecting rings, crossing rings and misplaced
    /// holes or polygons (``TopologyIssue``).
    public enum TopologyPolicy: Sendable, Equatable {
        /// Reject the document at the first defect (default; RFC 7946 geometry is simple).
        case reject
        /// Accept, and list every defect as a diagnostic.
        case report
        /// Do not check (trusted input; saves the sweep over every edge).
        case unchecked
    }

    /// Edge model given to every decoded path and ring (GeoJSON is coordinate-linear).
    public var edges: EdgeInterpolation = .coordinateLinear
    public var altitude: AltitudePolicy = .drop
    public var winding: WindingPolicy = .orientByRole
    public var limits: GeometryLimits = .standard
    /// Topology policy; ``TopologyPolicy/reject`` by default.
    public var topology: TopologyPolicy = .reject

    /// A decoder with the default policies.
    public init() {}

    /// Decodes UTF-8 bytes (strict JSON, RFC 8259).
    public func decode(_ bytes: some Sequence<UInt8>) throws(GeoJSONError) -> GeoJSONDocument {
        if edges == .greatCircle, winding == .orientByRole || winding == .requireRFC7946 {
            throw GeoJSONError(reason: .invalidOptions("great-circle rings need an explicit interior side"), path: "")
        }
        let root: JSONValue
        do {
            root = try JSONReader.parse(Array(bytes))
        } catch {
            throw GeoJSONError(reason: .syntax(error), path: "")
        }
        var context = Context(decoder: self)
        let content = try context.document(root)
        let bbox = try context.bbox(root, path: "")
        return GeoJSONDocument(content: content, bbox: bbox, diagnostics: context.diagnostics)
    }

    /// Decodes a string.
    public func decode(_ text: String) throws(GeoJSONError) -> GeoJSONDocument {
        try decode(Array(text.utf8))
    }

    struct Context {
        let decoder: GeoJSONDecoder
        var diagnostics: [GeoJSONDiagnostic] = []
        var totalVertices = 0

        init(decoder: GeoJSONDecoder) { self.decoder = decoder }

        func fail(_ reason: GeoJSONError.Reason, _ path: String) -> GeoJSONError {
            GeoJSONError(reason: reason, path: path)
        }

        mutating func document(_ value: JSONValue) throws(GeoJSONError) -> GeoJSONDocument.Content {
            let type = try typeName(value, "")
            try checkCRS(value)
            switch type {
            case "FeatureCollection":
                guard case .array(let items)? = value["features"] else {
                    throw fail(value["features"] == nil ? .missingMember("features") : .wrongType(expected: "array"), "/features")
                }
                var features: [GeoJSONFeature] = []
                for (i, item) in items.enumerated() {
                    features.append(try feature(item, "/features/\(i)"))
                }
                return .featureCollection(features)
            case "Feature":
                return .feature(try feature(value, ""))
            default:
                return .geometry(try geometry(value, "", depth: 1))
            }
        }

        func typeName(_ value: JSONValue, _ path: String) throws(GeoJSONError) -> String {
            guard case .object = value else { throw fail(.wrongType(expected: "object"), path) }
            guard let type = value["type"] else { throw fail(.missingMember("type"), path) }
            guard case .string(let name) = type else { throw fail(.wrongType(expected: "string"), path + "/type") }
            return name
        }

        func checkCRS(_ value: JSONValue) throws(GeoJSONError) {
            // RFC 7946 removed `crs`; accept only an explicit OGC CRS84 declaration.
            guard let crs = value["crs"] else { return }
            if case .null = crs { return }
            if case .string(let name)? = crs["properties"]?["name"],
               ["urn:ogc:def:crs:OGC:1.3:CRS84", "urn:ogc:def:crs:OGC::CRS84"].contains(name) {
                return
            }
            throw fail(.unsupportedCRS, "/crs")
        }

        mutating func feature(_ value: JSONValue, _ path: String) throws(GeoJSONError) -> GeoJSONFeature {
            guard try typeName(value, path) == "Feature" else { throw fail(.wrongType(expected: "Feature"), path + "/type") }
            var id: GeoJSONFeature.ID?
            switch value["id"] {
            case nil: id = nil
            case .string(let s)?: id = .string(s)
            case .number(let n)?: id = .number(n)
            default: throw fail(.wrongType(expected: "string or number"), path + "/id")
            }
            guard let geometryValue = value["geometry"] else { throw fail(.missingMember("geometry"), path) }
            var geometry: GeoGeometry?
            if case .null = geometryValue {
                geometry = nil
            } else {
                geometry = try self.geometry(geometryValue, path + "/geometry", depth: 1)
            }
            guard let properties = value["properties"] else { throw fail(.missingMember("properties"), path) }
            switch properties {
            case .null: return GeoJSONFeature(id: id, geometry: geometry, properties: nil)
            case .object: return GeoJSONFeature(id: id, geometry: geometry, properties: properties)
            default: throw fail(.wrongType(expected: "object or null"), path + "/properties")
            }
        }

        mutating func geometry(_ value: JSONValue, _ path: String, depth: Int) throws(GeoJSONError) -> GeoGeometry {
            let limits = decoder.limits
            guard depth <= limits.nestingDepth else {
                throw fail(.geometry(.limitExceeded(.nestingDepth, limit: limits.nestingDepth)), path)
            }
            let type = try typeName(value, path)
            if type == "GeometryCollection" {
                guard case .array(let items)? = value["geometries"] else {
                    throw fail(value["geometries"] == nil ? .missingMember("geometries") : .wrongType(expected: "array"), path + "/geometries")
                }
                var members: [GeoGeometry] = []
                for (i, item) in items.enumerated() {
                    members.append(try geometry(item, path + "/geometries/\(i)", depth: depth + 1))
                }
                return .collection(members)
            }
            guard let coordinates = value["coordinates"] else { throw fail(.missingMember("coordinates"), path) }
            let p = path + "/coordinates"
            switch type {
            case "Point":
                return .point(GeoPoint(try position(coordinates, p)))
            case "MultiPoint":
                return .multiPoint(try array(coordinates, p).enumerated().map { (i, item) throws(GeoJSONError) in
                    GeoPoint(try position(item, p + "/\(i)"))
                })
            case "LineString":
                return .path(try self.path(coordinates, p))
            case "MultiLineString":
                return .multiPath(try array(coordinates, p).enumerated().map { (i, item) throws(GeoJSONError) in
                    try self.path(item, p + "/\(i)")
                })
            case "Polygon":
                let rings = try array(coordinates, p)
                if rings.isEmpty { return .place(.empty) }
                return .place(try checked(Place(try polygon(rings, p)), p, multi: false))
            case "MultiPolygon":
                let items = try array(coordinates, p)
                if items.isEmpty { return .place(.empty) }
                var polygons: [GeoPolygon] = []
                for (i, item) in items.enumerated() {
                    let rings = try array(item, p + "/\(i)")
                    guard !rings.isEmpty else { throw fail(.geometry(.tooFewVertices(required: 4, found: 0)), p + "/\(i)") }
                    polygons.append(try polygon(rings, p + "/\(i)"))
                }
                let place: Place
                do {
                    place = try Place(polygons: polygons, limits: limits)
                } catch {
                    throw fail(.geometry(error), p)
                }
                return .place(try checked(place, p, multi: true))
            default:
                throw fail(.unknownType(type), path + "/type")
            }
        }

        /// Applies the topology policy; issue paths point at the ring or polygon concerned.
        mutating func checked(_ place: Place, _ path: String, multi: Bool) throws(GeoJSONError) -> Place {
            guard decoder.topology != .unchecked else { return place }
            let issues = place.topologyIssues(limit: decoder.topology == .reject ? 1 : 0)
            for issue in issues {
                let at: String
                switch issue.kind {
                case .selfIntersection(let polygon, let ring), .holeOutsideShell(let polygon, let ring),
                     .ringsCross(let polygon, _, let ring), .holesNested(let polygon, let ring, _):
                    at = path + (multi ? "/\(polygon)" : "") + "/\(ring)"
                case .polygonsOverlap(_, let polygon):
                    at = path + "/\(polygon)"
                }
                if decoder.topology == .reject { throw fail(.geometry(.invalidTopology(issue)), at) }
                diagnostics.append(GeoJSONDiagnostic(kind: .invalidTopology(issue), path: at))
            }
            return place
        }

        func array(_ value: JSONValue, _ path: String) throws(GeoJSONError) -> [JSONValue] {
            guard case .array(let items) = value else { throw fail(.wrongType(expected: "array"), path) }
            return items
        }

        mutating func position(_ value: JSONValue, _ path: String) throws(GeoJSONError) -> GeoCoordinate {
            guard case .array(let items) = value, items.count >= 2 else { throw fail(.invalidPosition, path) }
            var numbers: [Double] = []
            for item in items {
                guard case .number(let n) = item else { throw fail(.invalidPosition, path) }
                numbers.append(n.double)
            }
            if numbers.count > 2 {
                switch decoder.altitude {
                case .reject: throw fail(.altitudeNotAllowed, path)
                case .drop: diagnostics.append(GeoJSONDiagnostic(kind: .altitudeDropped, path: path))
                }
            }
            totalVertices += 1
            guard totalVertices <= decoder.limits.totalVertices else {
                throw fail(.geometry(.limitExceeded(.totalVertices, limit: decoder.limits.totalVertices)), path)
            }
            do {
                return try GeoCoordinate(longitude: numbers[0], latitude: numbers[1])
            } catch {
                let axis = (error == .nonFinite(.latitude) || error == .latitudeOutOfRange(numbers[1])) ? "/1" : "/0"
                throw fail(.geometry(error), path + axis)
            }
        }

        mutating func positions(_ value: JSONValue, _ path: String) throws(GeoJSONError) -> [GeoCoordinate] {
            let items = try array(value, path)
            guard items.count <= decoder.limits.verticesPerPart else {
                throw fail(.geometry(.limitExceeded(.verticesPerPart, limit: decoder.limits.verticesPerPart)), path)
            }
            var out: [GeoCoordinate] = []
            out.reserveCapacity(items.count)
            for (i, item) in items.enumerated() { out.append(try position(item, path + "/\(i)")) }
            if decoder.edges == .coordinateLinear {
                for i in 1..<max(1, out.count) where abs(out[i].longitude.degrees - out[i - 1].longitude.degrees) > 180 {
                    diagnostics.append(GeoJSONDiagnostic(kind: .edgeSpansOver180Longitude, path: path + "/\(i)"))
                }
            }
            return out
        }

        mutating func path(_ value: JSONValue, _ path: String) throws(GeoJSONError) -> GeoPath {
            let vertices = try positions(value, path)
            do {
                return try GeoPath(vertices, edges: decoder.edges, limits: decoder.limits)
            } catch {
                throw fail(.geometry(error), Self.locate(error, path))
            }
        }

        mutating func polygon(_ ringValues: [JSONValue], _ path: String) throws(GeoJSONError) -> GeoPolygon {
            guard ringValues.count <= decoder.limits.partsPerGeometry else {
                throw fail(.geometry(.limitExceeded(.partsPerGeometry, limit: decoder.limits.partsPerGeometry)), path)
            }
            var rings: [GeoRing] = []
            for (i, value) in ringValues.enumerated() {
                let rp = path + "/\(i)"
                var vertices = try positions(value, rp)
                if decoder.winding == .interiorRight { vertices.reverse() }
                do {
                    rings.append(try GeoRing(vertices, edges: decoder.edges, limits: decoder.limits))
                } catch {
                    throw fail(.geometry(error), Self.locate(error, rp))
                }
            }
            let shell = rings[0], holes = Array(rings.dropFirst())
            do {
                switch decoder.winding {
                case .orientByRole:
                    let (polygon, reversed) = try GeoPolygon.orienting(shell: shell, holes: holes, limits: decoder.limits)
                    for r in reversed {
                        diagnostics.append(GeoJSONDiagnostic(kind: .ringReversed, path: path + "/\(r)"))
                    }
                    return polygon
                case .requireRFC7946, .interiorLeft, .interiorRight:
                    return try GeoPolygon(shell: shell, holes: holes, limits: decoder.limits)
                }
            } catch {
                if case .ringOrientation(let ring) = error {
                    throw fail(.orientationNotAllowed, path + "/\(ring)")
                }
                throw fail(.geometry(error), path)
            }
        }

        static func locate(_ error: GeoError, _ path: String) -> String {
            switch error {
            case .duplicateVertex(let i), .antipodalEdge(let i): path + "/\(i)"
            default: path
            }
        }

        func bbox(_ value: JSONValue, path: String) throws(GeoJSONError) -> [Double]? {
            guard let member = value["bbox"] else { return nil }
            guard case .array(let items) = member, items.count == 4 || items.count == 6 else {
                throw fail(.invalidBBox, path + "/bbox")
            }
            var numbers: [Double] = []
            for item in items {
                guard case .number(let n) = item, n.double.isFinite else { throw fail(.invalidBBox, path + "/bbox") }
                numbers.append(n.double)
            }
            let half = numbers.count / 2
            // RFC 7946 §5.2: west may exceed east across the antimeridian; south must not exceed north.
            guard numbers[1] <= numbers[half + 1], abs(numbers[0]) <= 180, abs(numbers[half]) <= 180,
                  abs(numbers[1]) <= 90, abs(numbers[half + 1]) <= 90 else {
                throw fail(.invalidBBox, path + "/bbox")
            }
            return numbers
        }
    }
}

/// Writes `GeoGeometry` as RFC 7946 GeoJSON.
///
/// Output is deterministic: members in a fixed order, shortest round-trip
/// numbers. Only coordinate-linear geometry is written, because GeoJSON has no
/// great-circle edges; the whole Earth has no GeoJSON form either.
public struct GeoJSONEncoder: Sendable {
    /// An encoder.
    public init() {}

    /// A GeoJSON geometry object.
    public func encode(_ geometry: GeoGeometry) throws(GeoJSONError) -> String {
        try value(geometry, "").serialized
    }

    /// A GeoJSON Feature object.
    public func encode(_ feature: GeoJSONFeature) throws(GeoJSONError) -> String {
        try value(feature, "").serialized
    }

    /// A GeoJSON FeatureCollection object.
    public func encode(features: [GeoJSONFeature]) throws(GeoJSONError) -> String {
        var items: [JSONValue] = []
        for (i, f) in features.enumerated() { items.append(try value(f, "/features/\(i)")) }
        return JSONValue.object([("type", .string("FeatureCollection")), ("features", .array(items))]).serialized
    }

    func value(_ feature: GeoJSONFeature, _ path: String) throws(GeoJSONError) -> JSONValue {
        var members: [(key: String, value: JSONValue)] = [("type", .string("Feature"))]
        switch feature.id {
        case .string(let s)?: members.append(("id", .string(s)))
        case .number(let n)?: members.append(("id", .number(n)))
        case nil: break
        }
        members.append(("geometry", try feature.geometry.map { (g) throws(GeoJSONError) in try value(g, path + "/geometry") } ?? .null))
        members.append(("properties", feature.properties ?? .null))
        return .object(members)
    }

    func value(_ geometry: GeoGeometry, _ path: String) throws(GeoJSONError) -> JSONValue {
        func object(_ type: String, _ coordinates: JSONValue) -> JSONValue {
            .object([("type", .string(type)), ("coordinates", coordinates)])
        }
        switch geometry {
        case .point(let p): return object("Point", position(p.coordinate))
        case .multiPoint(let ps): return object("MultiPoint", .array(ps.map { position($0.coordinate) }))
        case .path(let p):
            try linear(p.edges, path)
            return object("LineString", positions(p.vertices))
        case .multiPath(let ps):
            for p in ps { try linear(p.edges, path) }
            return object("MultiLineString", .array(ps.map { positions($0.vertices) }))
        case .place(let place):
            switch place.kind {
            case .empty: return object("MultiPolygon", .array([]))
            case .earth: throw GeoJSONError(reason: .notRepresentable("the whole Earth has no GeoJSON form"), path: path)
            case .polygons:
                try linear(place.edges ?? .coordinateLinear, path)
                let polygons = place.polygons.map { polygon in JSONValue.array(polygon.rings.map { positions($0.vertices) }) }
                return polygons.count == 1 ? object("Polygon", polygons[0]) : object("MultiPolygon", .array(polygons))
            }
        case .collection(let members):
            var items: [JSONValue] = []
            for (i, m) in members.enumerated() { items.append(try value(m, path + "/geometries/\(i)")) }
            return .object([("type", .string("GeometryCollection")), ("geometries", .array(items))])
        }
    }

    func linear(_ edges: EdgeInterpolation, _ path: String) throws(GeoJSONError) {
        guard edges == .coordinateLinear else {
            throw GeoJSONError(reason: .notRepresentable("GeoJSON edges are coordinate-linear"), path: path)
        }
    }

    func position(_ c: GeoCoordinate) -> JSONValue {
        .array([.number(JSONNumber(c.longitude.degrees)), .number(JSONNumber(c.latitude.degrees))])
    }

    func positions(_ cs: [GeoCoordinate]) -> JSONValue { .array(cs.map(position)) }
}
