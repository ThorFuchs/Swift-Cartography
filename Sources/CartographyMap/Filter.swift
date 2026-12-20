// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyNaturalEarth
import Foundation

/// A bounded, typed predicate over the normalized semantics of a catalog layer
/// (declarations.md §5.1). No property paths, expressions or numeric cutoffs
/// other than an audited rank: every operation names what it reads.
///
/// Evaluation is three-valued. A feature whose field is missing is *unknown*;
/// unknown never passes, `not` keeps it unknown, and the receipt counts the
/// features excluded that way apart from those the filter rejected.
public indirect enum LayerFilter: Sendable, Equatable {
    /// Exact identity: catalog feature ids, or `admin0` references on the countries layer.
    case ids([FeatureRef])
    /// Natural Earth feature classes of the layer's role (``admittedClasses``), matched without case.
    case featureClass([String])
    /// Administrative capital status of populated places, derived from their feature class.
    case capitalStatus([CapitalStatus])
    /// Features whose audited rank (smaller is more important) is at most `maxRank`.
    case rank(maxRank: Int)
    /// Populated places whose country relation (`ADM0_A3`) is the referenced country. A code relation, not a spatial test.
    case adminWithin(FeatureRef)
    /// Features whose geometry meets the bounds (boundary included).
    case intersectsBounds(BoundsSpec)
    /// Countries, or populated places through their country relation, in one of the named
    /// regions of a Natural Earth grouping (``admittedRegions``). A grouping, not a political statement.
    case region(RegionScheme, [String])
    /// Every term holds (unknown when none fails and one is unknown).
    case and([LayerFilter])
    /// Some term holds (unknown when none holds and one is unknown).
    case or([LayerFilter])
    /// The term does not hold; unknown stays unknown.
    case not(LayerFilter)

    /// Capital status of a populated place.
    public enum CapitalStatus: String, Sendable, Equatable, CaseIterable {
        /// `Admin-0 capital`.
        case national
        /// `Admin-0 capital alt`: a second national capital (seat of government, judicial capital).
        case nationalAlternate
        /// `Admin-1 capital`, `Admin-1 region capital` and `Admin-0 region capital`.
        case regional
        /// Any other admitted populated-place class.
        case none
    }

    /// A Natural Earth grouping of countries.
    public enum RegionScheme: String, Sendable, Equatable, CaseIterable {
        /// `CONTINENT`.
        case continent
        /// `REGION_UN`: United Nations geoscheme region.
        case unRegion
        /// `SUBREGION`: United Nations geoscheme subregion.
        case unSubregion
        /// `REGION_WB`: World Bank region.
        case worldBankRegion

        var field: String {
            switch self {
            case .continent: "classification.CONTINENT"
            case .unRegion: "classification.REGION_UN"
            case .unSubregion: "classification.SUBREGION"
            case .worldBankRegion: "classification.REGION_WB"
            }
        }
    }

    /// The region names each scheme admits (Natural Earth v5.1.2, Standard and Detail).
    public static let admittedRegions: [RegionScheme: [String]] = [
        .continent: ["Africa", "Antarctica", "Asia", "Europe", "North America", "Oceania", "Seven seas (open ocean)", "South America"],
        .unRegion: ["Africa", "Americas", "Antarctica", "Asia", "Europe", "Oceania"],
        .unSubregion: ["Antarctica", "Australia and New Zealand", "Caribbean", "Central America", "Central Asia", "Eastern Africa",
                       "Eastern Asia", "Eastern Europe", "Melanesia", "Micronesia", "Middle Africa", "Northern Africa",
                       "Northern America", "Northern Europe", "Polynesia", "Seven seas (open ocean)", "South America",
                       "South-Eastern Asia", "Southern Africa", "Southern Asia", "Southern Europe", "Western Africa",
                       "Western Asia", "Western Europe"],
        .worldBankRegion: ["Antarctica", "East Asia & Pacific", "Europe & Central Asia", "Latin America & Caribbean",
                           "Middle East & North Africa", "North America", "South Asia", "Sub-Saharan Africa"],
    ]

    /// Deepest admitted nesting of `and`, `or` and `not`.
    public static let maxDepth = 6
    /// Most admitted operations in one filter, combinators included.
    public static let maxTerms = 64

    /// The feature classes a role admits (Natural Earth v5.1.2, Standard and Detail).
    public static let admittedClasses: [CatalogRole: [String]] = [
        .countries: ["Admin-0 country"],
        .populatedPlaces: ["Admin-0 capital", "Admin-0 capital alt", "Admin-0 region capital", "Admin-1 capital",
                           "Admin-1 region capital", "Populated place", "Historic place", "Scientific station",
                           "Meteorological Station"],
        .land: ["Land", "Null island"],
        .coastlines: ["Coastline", "Null island"],
        .rivers: ["River", "River (Intermittent)", "Canal", "Lake Centerline"],
        .lakes: ["Lake", "Reservoir", "Alkaline Lake"],
        .elevationPoints: ["mountain", "pass", "depression", "cape", "spot elevation", "plateau"],
        .airports: ["Airport"],
        .ports: ["Port"],
        .boundaries: ["International boundary (verify)", "Disputed (please verify)", "Line of control (please verify)",
                      "Indefinite (please verify)", "Indeterminant frontier", "Overlay limit", "Lease limit", "Unrecognized"],
        .disputedBoundaries: ["Claim boundary", "Breakaway", "Reference line", "Elusive frontier"],
    ]

    /// The audited rank field of a role. Land and coastlines carry no usable rank and admit no rank filter.
    public static let rankFields: [CatalogRole: String] = [
        .countries: "cartography.LABELRANK",
        .populatedPlaces: "cartography.SCALERANK",
        .rivers: "cartography.scalerank",
        .lakes: "cartography.scalerank",
        .elevationPoints: "cartography.scalerank",
        .airports: "cartography.scalerank",
        .ports: "cartography.scalerank",
        .boundaries: "cartography.SCALERANK",
        .disputedBoundaries: "cartography.SCALERANK",
    ]

    static let capitalClasses: [String: CapitalStatus] = [
        "admin-0 capital": .national, "admin-0 capital alt": .nationalAlternate,
        "admin-1 capital": .regional, "admin-1 region capital": .regional, "admin-0 region capital": .regional,
    ]

    /// Checks size, depth and vocabulary for `role` and returns the filter with
    /// feature classes in their admitted spelling.
    public func validated(for role: CatalogRole) throws(MapError) -> LayerFilter {
        var terms = 0
        return try validated(role, depth: 1, terms: &terms)
    }

    private func validated(_ role: CatalogRole, depth: Int, terms: inout Int) throws(MapError) -> LayerFilter {
        terms += 1
        guard terms <= Self.maxTerms else { throw .invalid("filter has more than \(Self.maxTerms) operations") }
        guard depth <= Self.maxDepth else { throw .invalid("filter nests deeper than \(Self.maxDepth)") }
        switch self {
        case .ids(let refs):
            guard !refs.isEmpty else { throw .invalid("filter ids needs at least one reference") }
            for ref in refs where ref.namespace != .featureID {
                guard ref.kind == "admin0", role == .countries else {
                    throw .invalid("filter ids: \(ref) is a country alias; use feature ids on the \(role.rawValue) layer")
                }
            }
            return self
        case .featureClass(let values):
            guard !values.isEmpty else { throw .invalid("filter featureClass needs at least one value") }
            let admitted = Self.admittedClasses[role] ?? []
            var out: [String] = []
            for v in values {
                guard let a = admitted.first(where: { $0.lowercased() == v.lowercased() }) else {
                    throw .invalid("filter featureClass: \(v) is not a \(role.rawValue) class (admitted: \(admitted.joined(separator: ", ")))")
                }
                if !out.contains(a) { out.append(a) }
            }
            return .featureClass(out)
        case .capitalStatus(let values):
            guard role == .populatedPlaces else { throw .invalid("filter capitalStatus applies to populatedPlaces only") }
            guard !values.isEmpty else { throw .invalid("filter capitalStatus needs at least one value") }
            return self
        case .rank(let maxRank):
            guard Self.rankFields[role] != nil else { throw .invalid("filter rank: \(role.rawValue) has no audited rank") }
            guard maxRank >= 0 else { throw .invalid("filter rank: maxRank must not be negative") }
            return self
        case .adminWithin(let ref):
            guard role == .populatedPlaces else { throw .invalid("filter adminWithin applies to populatedPlaces only") }
            guard ref.kind == "admin0" else { throw .invalid("filter adminWithin needs an admin0 reference") }
            return self
        case .intersectsBounds:
            return self
        case .region(let scheme, let values):
            guard role == .countries || role == .populatedPlaces else { throw .invalid("filter region applies to countries and populatedPlaces") }
            guard !values.isEmpty else { throw .invalid("filter region needs at least one value") }
            let admitted = Self.admittedRegions[scheme] ?? []
            var out: [String] = []
            for v in values {
                guard let a = admitted.first(where: { $0.lowercased() == v.lowercased() }) else {
                    throw .invalid("filter region: \(v) is not a \(scheme.rawValue) (admitted: \(admitted.joined(separator: ", ")))")
                }
                if !out.contains(a) { out.append(a) }
            }
            return .region(scheme, out)
        case .and(let list), .or(let list):
            guard !list.isEmpty else { throw .invalid("filter and/or needs at least one term") }
            var out: [LayerFilter] = []
            for f in list { out.append(try f.validated(role, depth: depth + 1, terms: &terms)) }
            if case .and = self { return .and(out) }
            return .or(out)
        case .not(let inner):
            return .not(try inner.validated(role, depth: depth + 1, terms: &terms))
        }
    }
}

/// Three-valued truth of a filter for one feature.
enum FilterTruth: Equatable {
    case yes, no, unknown

    static func all(_ values: some Sequence<FilterTruth>) -> FilterTruth {
        var unknown = false
        for v in values {
            if v == .no { return .no }
            if v == .unknown { unknown = true }
        }
        return unknown ? .unknown : .yes
    }

    static func any(_ values: some Sequence<FilterTruth>) -> FilterTruth {
        var unknown = false
        for v in values {
            if v == .yes { return .yes }
            if v == .unknown { unknown = true }
        }
        return unknown ? .unknown : .no
    }

    var negated: FilterTruth {
        switch self {
        case .yes: .no
        case .no: .yes
        case .unknown: .unknown
        }
    }
}

/// A filter bound to one layer: references resolved once, then evaluated per feature.
struct BoundFilter {
    let filter: LayerFilter
    let role: CatalogRole
    /// Feature ids per `ids` operation, in operation order.
    let idSets: [Set<FeatureID>]
    /// Country codes (`ADM0_A3`) per `adminWithin` operation, in operation order.
    let countryCodes: [String]
    /// Country properties by Natural Earth code, for region filters on populated places.
    let countries: [String: [String: PropertyValue]]

    init(_ filter: LayerFilter, role: CatalogRole, resolve: (FeatureRef) throws(MapError) -> CatalogFeature,
         countries loadCountries: () throws(MapError) -> [CatalogFeature] = { [] }) throws(MapError) {
        self.filter = filter
        self.role = role
        var idSets: [Set<FeatureID>] = []
        var codes: [String] = []
        var needsCountries = false
        func walk(_ f: LayerFilter) throws(MapError) {
            switch f {
            case .ids(let refs):
                var set = Set<FeatureID>()
                for ref in refs {
                    if ref.namespace == .featureID { set.insert(FeatureID(ref.value)) } else { set.insert(try resolve(ref).id) }
                }
                idSets.append(set)
            case .adminWithin(let ref):
                let country = try resolve(ref)
                guard let code = country.properties["identifiers.naturalEarthAdm0A3"]?.stringValue else {
                    throw .invalid("filter adminWithin: \(ref) has no Natural Earth country code")
                }
                codes.append(code)
            case .region:
                needsCountries = role == .populatedPlaces
            case .and(let list), .or(let list):
                for t in list { try walk(t) }
            case .not(let inner):
                try walk(inner)
            default:
                break
            }
        }
        try walk(filter)
        self.idSets = idSets
        self.countryCodes = codes
        var byCode: [String: [String: PropertyValue]] = [:]
        if needsCountries {
            for c in try loadCountries() {
                if let code = c.properties["identifiers.naturalEarthAdm0A3"]?.stringValue { byCode[code] = c.properties }
            }
        }
        self.countries = byCode
    }

    func evaluate(_ feature: CatalogFeature) -> FilterTruth {
        var ids = 0, codes = 0
        return evaluate(filter, feature, &ids, &codes)
    }

    private func evaluate(_ f: LayerFilter, _ feature: CatalogFeature, _ ids: inout Int, _ codes: inout Int) -> FilterTruth {
        let p = feature.properties
        switch f {
        case .ids:
            defer { ids += 1 }
            return idSets[ids].contains(feature.id) ? .yes : .no
        case .featureClass(let values):
            guard let c = p["featureClass"]?.stringValue else { return .unknown }
            return values.contains { $0.lowercased() == c.lowercased() } ? .yes : .no
        case .capitalStatus(let values):
            guard let c = p["featureClass"]?.stringValue?.lowercased() else { return .unknown }
            return values.contains(LayerFilter.capitalClasses[c] ?? .none) ? .yes : .no
        case .rank(let maxRank):
            guard let field = LayerFilter.rankFields[role], let r = p[field]?.doubleValue else { return .unknown }
            return r <= Double(maxRank) ? .yes : .no
        case .adminWithin:
            defer { codes += 1 }
            guard let code = p["relations.ADM0_A3"]?.stringValue else { return .unknown }
            return code == countryCodes[codes] ? .yes : .no
        case .intersectsBounds(let b):
            return GeoBoxTest(b).meets(feature.geometry.geoGeometry) ? .yes : .no
        case .region(let scheme, let values):
            var source = p
            if role == .populatedPlaces {
                guard let code = p["relations.ADM0_A3"]?.stringValue, let country = countries[code] else { return .unknown }
                source = country
            }
            guard let v = source[scheme.field]?.stringValue else { return .unknown }
            return values.contains(v) ? .yes : .no
        case .and(let list):
            // Evaluate every term so the id and code cursors stay aligned.
            return FilterTruth.all(list.map { evaluate($0, feature, &ids, &codes) })
        case .or(let list):
            return FilterTruth.any(list.map { evaluate($0, feature, &ids, &codes) })
        case .not(let inner):
            return evaluate(inner, feature, &ids, &codes).negated
        }
    }
}

/// Exact intersection of a geometry with a longitude/latitude box.
///
/// Coordinate-linear edges are straight in longitude/latitude, so the test is
/// planar in degrees and exact. Great-circle edges are followed in steps of at
/// most a quarter degree.
struct GeoBoxTest {
    /// One or two boxes (west, south, east, north); two when the bounds cross the antimeridian.
    let boxes: [(Double, Double, Double, Double)]

    init(_ b: BoundsSpec) {
        switch b.longitudeMode {
        case .crossesAntimeridian: boxes = [(b.west, b.south, 180, b.north), (-180, b.south, b.east, b.north)]
        default: boxes = [(b.west, b.south, b.east, b.north)]
        }
    }

    func meets(_ g: GeoGeometry) -> Bool {
        switch g {
        case .point(let p): return contains(p.coordinate)
        case .multiPoint(let ps): return ps.contains { contains($0.coordinate) }
        case .path(let path): return meets(chain: Self.chain(path.vertices, path.edges))
        case .multiPath(let paths): return paths.contains { meets(chain: Self.chain($0.vertices, $0.edges)) }
        case .place(let place):
            switch place.kind {
            case .empty: return false
            case .earth: return true
            case .polygons: return place.polygons.contains(where: meets(polygon:))
            }
        case .collection(let members): return members.contains(where: meets)
        }
    }

    func contains(_ c: GeoCoordinate) -> Bool {
        let x = c.longitude.degrees, y = c.latitude.degrees
        return boxes.contains { x >= $0.0 && x <= $0.2 && y >= $0.1 && y <= $0.3 }
    }

    func meets(chain: [(Double, Double)]) -> Bool {
        if let first = chain.first, boxes.contains(where: { Self.inside(first, $0) }) { return true }
        for i in 1..<max(chain.count, 1) {
            for box in boxes where Self.segment(chain[i - 1], chain[i], meets: box) { return true }
        }
        return false
    }

    func meets(polygon: GeoPolygon) -> Bool {
        let rings = polygon.rings.map { Self.chain($0.vertices, $0.edges) }
        for ring in rings where meets(chain: ring) { return true }
        // No edge meets a box: a box lies wholly inside the polygon or wholly outside it.
        for box in boxes {
            let probe = ((box.0 + box.2) / 2, (box.1 + box.3) / 2)
            if Self.inside(probe, ring: rings[0]), !rings.dropFirst().contains(where: { Self.inside(probe, ring: $0) }) { return true }
        }
        return false
    }

    static func chain(_ vertices: [GeoCoordinate], _ edges: EdgeInterpolation) -> [(Double, Double)] {
        let points = vertices.map { ($0.longitude.degrees, $0.latitude.degrees) }
        guard edges == .greatCircle, points.count >= 2 else { return points }
        var out: [(Double, Double)] = [points[0]]
        for i in 1..<vertices.count {
            let a = vertices[i - 1].unitVector, b = vertices[i].unitVector
            let angle = atan2(a.cross(b).length, a.dot(b))
            let steps = max(1, Int((angle * 180 / .pi / 0.25).rounded(.up)))
            if steps > 1, angle > 0 {
                for s in 1..<steps {
                    // Spherical linear interpolation along the minor arc.
                    let t = Double(s) / Double(steps)
                    let v = a.scaled(sin((1 - t) * angle) / sin(angle)) + b.scaled(sin(t * angle) / sin(angle))
                    out.append((atan2(v.y, v.x) * 180 / .pi, asin(max(-1, min(1, v.z / v.length))) * 180 / .pi))
                }
            }
            out.append(points[i])
        }
        return out
    }

    static func inside(_ p: (Double, Double), _ box: (Double, Double, Double, Double)) -> Bool {
        p.0 >= box.0 && p.0 <= box.2 && p.1 >= box.1 && p.1 <= box.3
    }

    /// Liang–Barsky: does the closed segment meet the closed box?
    static func segment(_ a: (Double, Double), _ b: (Double, Double), meets box: (Double, Double, Double, Double)) -> Bool {
        var t0 = 0.0, t1 = 1.0
        let dx = b.0 - a.0, dy = b.1 - a.1
        for (p, q) in [(-dx, a.0 - box.0), (dx, box.2 - a.0), (-dy, a.1 - box.1), (dy, box.3 - a.1)] {
            if p == 0 {
                if q < 0 { return false }
            } else {
                let r = q / p
                if p < 0 { if r > t1 { return false }; t0 = max(t0, r) } else { if r < t0 { return false }; t1 = min(t1, r) }
            }
        }
        return t0 <= t1
    }

    /// Even–odd point in ring, planar in degrees.
    static func inside(_ p: (Double, Double), ring: [(Double, Double)]) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = ring[i], b = ring[j]
            if (a.1 > p.1) != (b.1 > p.1), p.0 < (b.0 - a.0) * (p.1 - a.1) / (b.1 - a.1) + a.0 { inside.toggle() }
            j = i
        }
        return inside
    }
}
