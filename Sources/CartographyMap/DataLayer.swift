// SPDX-License-Identifier: Apache-2.0
import CartographyCore

// The data layer of a map (docs/data-maps.md): one table of observations
// drawn over the reference layers. The author states every number; nothing is
// looked up, estimated or filled in.

/// The place of one row in a regional data map.
public enum DataRegion: Sendable {
    /// A catalog feature, for example a country by its ISO code.
    case catalog(FeatureRef)
    /// The author's own area under an id.
    case area(id: String, geometry: GeoGeometry)

    /// The row's identity: the reference value or the area's id.
    public var id: String {
        switch self {
        case .catalog(let ref): ref.value
        case .area(let id, _): id
        }
    }
}

/// A region with its value; `nil` means no data, which is never drawn as zero.
public struct RegionValue: Sendable {
    public let region: DataRegion
    public let value: Double?
    /// A regional value.
    public init(_ region: DataRegion, value: Double?) {
        self.region = region
        self.value = value
    }
}

/// A region with its class in two measures, counted from 0 (lowest).
public struct RegionClasses: Sendable {
    public let region: DataRegion
    public let a: Int
    public let b: Int
    /// A pair of classes.
    public init(_ region: DataRegion, a: Int, b: Int) {
        self.region = region
        self.a = a
        self.b = b
    }
}

/// A site with a magnitude, optionally named on the map.
public struct SiteValue: Sendable, Equatable {
    public let coordinate: GeoCoordinate
    public let value: Double
    public let label: String?
    /// A measured site.
    public init(_ coordinate: GeoCoordinate, value: Double, label: String? = nil) {
        self.coordinate = coordinate
        self.value = value
        self.label = label
    }
}

/// A named site.
public struct NamedSite: Sendable, Equatable {
    public let name: String
    public let coordinate: GeoCoordinate
    /// A named site.
    public init(_ name: String, _ coordinate: GeoCoordinate) {
        self.name = name
        self.coordinate = coordinate
    }
}

/// A named longitude/latitude extent.
public struct NamedBounds: Sendable, Equatable {
    public let name: String
    public let bounds: BoundsSpec
    /// A named extent.
    public init(_ name: String, _ bounds: BoundsSpec) {
        self.name = name
        self.bounds = bounds
    }
}

/// A waypoint of a route. `value` belongs to the segment that starts here; the last one has none.
public struct RouteWaypoint: Sendable, Equatable {
    public let route: String
    public let order: Int
    public let coordinate: GeoCoordinate
    public let value: Double
    /// A waypoint; waypoints of one route are connected by rising `order`.
    public init(route: String, order: Int, _ coordinate: GeoCoordinate, value: Double) {
        self.route = route
        self.order = order
        self.coordinate = coordinate
        self.value = value
    }
}

/// A direction and magnitude observed at a place.
public struct GeoVector: Sendable, Equatable {
    public let coordinate: GeoCoordinate
    /// Where the vector points to, in degrees clockwise from true north, in [0, 360).
    public let direction: Double
    public let magnitude: Double
    /// A vector. For wind reported by where it comes from, add 180° first.
    public init(_ coordinate: GeoCoordinate, direction: Double, magnitude: Double) {
        self.coordinate = coordinate
        self.direction = direction
        self.magnitude = magnitude
    }
}

/// A complete regular grid of samples in longitude and latitude.
public struct GeoGrid: Sendable, Equatable {
    /// The outer edges of the outermost cells; samples lie at the cell centres.
    public let bounds: BoundsSpec
    public let columns: Int
    public let rows: Int
    /// Row by row from the north, each row from west to east.
    public let values: [Double]

    /// The most cells a grid may have.
    public static let maximumCells = 20_000

    /// A grid; throws when the number of values is not `columns` × `rows` or a value is not finite.
    public init(bounds: BoundsSpec, columns: Int, rows: Int, values: [Double]) throws(MapError) {
        guard (1...Self.maximumCells).contains(columns), (1...Self.maximumCells).contains(rows), columns * rows <= Self.maximumCells else {
            throw .invalid("a grid has 1 to \(Self.maximumCells) cells")
        }
        guard values.count == columns * rows else {
            throw .invalid("a grid of \(columns) × \(rows) needs \(columns * rows) values, found \(values.count)")
        }
        guard values.allSatisfy(\.isFinite) else { throw .invalid("grid values must be finite") }
        self.bounds = bounds
        self.columns = columns
        self.rows = rows
        self.values = values
    }
}

/// How numbers become colours.
public struct ColorScale: Sendable, Equatable {
    /// The kind of scale.
    public enum Kind: Sendable, Equatable {
        /// From low to high. Without a domain, the data's range widened to round numbers.
        case sequential(domain: ClosedRange<Double>?)
        /// Two directions away from `midpoint`. Without a domain, symmetric around it.
        case diverging(midpoint: Double, domain: ClosedRange<Double>?)
        /// Classes between rising `breaks`; a value on a break belongs to the class above it.
        case classes(breaks: [Double])
    }
    public let kind: Kind
    /// Colours from low to high; empty takes the default palette.
    public let colors: [Paint]
    /// The colour of regions without data.
    public let missing: Paint

    /// The default colour of regions without data.
    public static let defaultMissing = Paint.rgb(0xCF, 0xCF, 0xCB)
    /// A sequential scale over the data's range in the default colours.
    public static let automatic = try! ColorScale(.sequential(domain: nil))

    /// A scale; throws on an empty domain, breaks that do not rise or a wrong number of colours
    /// (at least two; an odd number for a diverging scale; one more than the breaks for classes).
    public init(_ kind: Kind, colors: [Paint] = [], missing: Paint = ColorScale.defaultMissing) throws(MapError) {
        func check(_ domain: ClosedRange<Double>?) throws(MapError) {
            guard let domain else { return }
            guard domain.lowerBound.isFinite, domain.upperBound.isFinite, domain.lowerBound < domain.upperBound else {
                throw .invalid("a colour domain needs two rising finite numbers")
            }
        }
        guard !colors.contains(.none), missing != .none else { throw .invalid("a colour scale needs colours, not none") }
        switch kind {
        case .sequential(let domain):
            try check(domain)
            guard colors.isEmpty || colors.count >= 2 else { throw .invalid("a sequential scale needs at least two colours") }
        case .diverging(let midpoint, let domain):
            try check(domain)
            guard midpoint.isFinite else { throw .invalid("the midpoint must be finite") }
            if let domain, !(domain.lowerBound < midpoint && midpoint < domain.upperBound) { throw .invalid("the midpoint must lie inside the domain") }
            guard colors.isEmpty || (colors.count >= 3 && colors.count % 2 == 1) else { throw .invalid("a diverging scale needs an odd number of colours, at least three") }
        case .classes(let breaks):
            guard (1...11).contains(breaks.count), breaks.allSatisfy(\.isFinite), zip(breaks, breaks.dropFirst()).allSatisfy({ $0 < $1 }) else {
                throw .invalid("classes need 1 to 11 rising breaks")
            }
            guard colors.isEmpty || colors.count == breaks.count + 1 else { throw .invalid("\(breaks.count) breaks need \(breaks.count + 1) colours, found \(colors.count)") }
        }
        self.kind = kind
        self.colors = colors
        self.missing = missing
    }
}

/// The key to the data.
public enum DataLegend: Sendable, Equatable {
    /// In `corner`, or in the first free one. `title` says what is shown, `unit` in which unit.
    case shown(corner: InsetCorner?, title: String?, unit: String?)
    case hidden
    /// In the first free corner, without a title.
    public static let automatic = DataLegend.shown(corner: nil, title: nil, unit: nil)
}

/// One table of observations and how it is drawn.
public struct DataLayer: Sendable {
    /// The data map types and their data. Lengths are in frame units.
    public enum Content: Sendable {
        /// Regions coloured by a comparable value, such as a rate.
        case choropleth([RegionValue], scale: ColorScale)
        /// Regions coloured by their classes in two measures; `classes` per measure (2 or 3).
        /// `colors[b][a]` replaces the default palette. The names appear in the legend.
        case bivariateChoropleth([RegionClasses], classes: Int, names: (a: String, b: String), colors: [[Paint]])
        /// Filled contours of a Gaussian density of points on the map plane, as a share of its peak.
        case densityContours([GeoCoordinate], bandwidth: Double, levels: Int)
        /// Points counted in hexagons of the map plane.
        case hexbin([GeoCoordinate], radius: Double, scale: ColorScale)
        /// Outlined longitude/latitude extents.
        case boundingBoxes([NamedBounds])
        /// Filled contours of a sampled field, linear between the samples.
        case gridContours(GeoGrid, scale: ColorScale)
        /// A sampled field as coloured cells.
        case gridRaster(GeoGrid, scale: ColorScale)
        /// The part of the map that is nearest to each site on the map plane.
        case voronoi([NamedSite])
        /// Routes along great circles, each segment coloured by its value.
        case valuedRoute([RouteWaypoint], scale: ColorScale)
        /// Arrows whose length is proportional to the magnitude.
        case vectorArrows([GeoVector], maximumLength: Double)
        /// Spikes whose height is proportional to the value.
        case spikes([SiteValue], maximumHeight: Double)
        /// Circles whose area is proportional to the value.
        case proportionalSymbols([SiteValue], maximumRadius: Double)
        /// Sites around a centre with rings of equal distance in kilometres (automatic when empty).
        case distanceRings(center: NamedSite, sites: [NamedSite], rings: [Double])
    }

    public let content: Content
    /// The layer the data is drawn directly above; `nil` puts areas above the last area layer and symbols on top.
    public let above: String?
    /// The colour of symbols, arrows, spikes, boxes, cells and rings; not for types with a colour scale.
    public let color: Paint?
    public let legend: DataLegend

    /// The scene layer id of data items.
    public static let layerID = "data"
    /// The most rows a data layer may have.
    public static let maximumRows = 20_000

    /// A data layer; throws when the rows contradict the type (repeated ids, negative magnitudes, a route of one point, …).
    public init(_ content: Content, above: String? = nil, color: Paint? = nil, legend: DataLegend = .automatic) throws(MapError) {
        try Self.validate(content)
        if let color {
            guard color != .none else { throw .invalid("data: the colour must not be none") }
            guard content.takesColor else { throw .invalid("data: \(content.type) takes its colours from a scale, not from color") }
        }
        if case .shown(_, let title, let unit) = legend, title?.allSatisfy(\.isWhitespace) == true || unit?.allSatisfy(\.isWhitespace) == true {
            throw .invalid("data: the legend's title and unit must not be empty")
        }
        self.content = content
        self.above = above
        self.color = color
        self.legend = legend
    }

    private static func validate(_ content: Content) throws(MapError) {
        let type = content.type, count = content.rowCount
        guard count >= 1 else { throw .invalid("data: \(type) needs at least one row") }
        guard count <= maximumRows else { throw .invalid("data: \(type) has \(count) rows, at most \(maximumRows)") }
        func unique(_ ids: [String], _ what: String) throws(MapError) {
            var seen = Set<String>()
            for id in ids {
                guard !id.allSatisfy(\.isWhitespace) else { throw .invalid("data: a \(what) is empty") }
                guard seen.insert(id).inserted else { throw .invalid("data: \(what) \(id) repeated") }
            }
        }
        func size(_ v: Double, _ range: ClosedRange<Double>, _ what: String) throws(MapError) {
            guard range.contains(v) else { throw .invalid("data: \(what) must be in \(Int(range.lowerBound))...\(Int(range.upperBound))") }
        }
        func magnitudes(_ values: [Double]) throws(MapError) {
            guard values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw .invalid("data: \(type) needs finite values that are not negative") }
        }
        switch content {
        case .choropleth(let rows, _):
            try unique(rows.map(\.region.id), "region")
            guard rows.allSatisfy({ $0.value?.isFinite ?? true }) else { throw .invalid("data: values must be finite") }
        case .bivariateChoropleth(let rows, let classes, let names, let colors):
            try unique(rows.map(\.region.id), "region")
            guard (2...3).contains(classes) else { throw .invalid("data: bivariateChoropleth takes 2 or 3 classes per measure") }
            for row in rows where !(0..<classes).contains(row.a) || !(0..<classes).contains(row.b) {
                throw .invalid("data: region \(row.region.id): classes run from 0 to \(classes - 1)")
            }
            guard !names.a.allSatisfy(\.isWhitespace), !names.b.allSatisfy(\.isWhitespace) else { throw .invalid("data: both measures need a name") }
            guard colors.isEmpty || (colors.count == classes && colors.allSatisfy { $0.count == classes && !$0.contains(.none) }) else {
                throw .invalid("data: bivariateChoropleth needs \(classes) rows of \(classes) colours")
            }
        case .densityContours(_, let bandwidth, let levels):
            try size(bandwidth, 2...200, "bandwidth")
            guard (1...12).contains(levels) else { throw .invalid("data: levels must be in 1...12") }
        case .hexbin(_, let radius, _):
            try size(radius, 2...200, "radius")
        case .boundingBoxes(let rows):
            try unique(rows.map(\.name), "place")
        case .gridContours(let grid, _):
            guard grid.columns >= 2, grid.rows >= 2 else { throw .invalid("data: gridContours needs at least 2 × 2 samples") }
        case .gridRaster:
            break
        case .voronoi(let sites):
            try unique(sites.map(\.name), "site")
            guard sites.count <= 2000 else { throw .invalid("data: voronoi takes at most 2000 sites") }
        case .valuedRoute(let rows, _):
            guard rows.allSatisfy(\.value.isFinite) else { throw .invalid("data: values must be finite") }
            for (route, points) in content.routes {
                guard !route.allSatisfy(\.isWhitespace) else { throw .invalid("data: a route is empty") }
                guard points.count >= 2 else { throw .invalid("data: route \(route) needs at least two waypoints") }
                for (p, q) in zip(points, points.dropFirst()) {
                    guard p.order < q.order else { throw .invalid("data: route \(route): order \(q.order) repeated") }
                    guard !p.coordinate.isSamePoint(as: q.coordinate) else { throw .invalid("data: route \(route): waypoints \(p.order) and \(q.order) are the same place") }
                    guard !p.coordinate.isAntipodal(to: q.coordinate) else { throw .invalid("data: route \(route): waypoints \(p.order) and \(q.order) are antipodal, the way between them is ambiguous") }
                }
            }
        case .vectorArrows(let rows, let length):
            try magnitudes(rows.map(\.magnitude))
            guard rows.allSatisfy({ $0.direction >= 0 && $0.direction < 360 }) else { throw .invalid("data: directions are degrees in [0, 360)") }
            guard !rows.contains(where: \.coordinate.isPole) else { throw .invalid("data: a direction is undefined at a pole") }
            try size(length, 4...200, "maximumLength")
        case .spikes(let rows, let height):
            try magnitudes(rows.map(\.value))
            try size(height, 4...400, "maximumHeight")
        case .proportionalSymbols(let rows, let radius):
            try magnitudes(rows.map(\.value))
            try size(radius, 1...200, "maximumRadius")
        case .distanceRings(let center, let sites, let rings):
            try unique([center.name] + sites.map(\.name), "site")
            guard rings.count <= 20, rings.allSatisfy({ $0 > 0 && $0 <= DataLayer.maximumDistance }), zip(rings, rings.dropFirst()).allSatisfy({ $0 < $1 }) else {
                throw .invalid("data: rings are at most 20 rising distances up to \(Int(DataLayer.maximumDistance)) km")
            }
            guard !sites.isEmpty || !rings.isEmpty else { throw .invalid("data: distanceRings needs sites or rings") }
        }
        if let labels = content.siteLabels, labels.contains(where: { $0.allSatisfy(\.isWhitespace) }) { throw .invalid("data: a label is empty") }
    }

    /// The Earth's mean radius in kilometres, for distances on the sphere.
    static let earthRadius = 6371.0088
    /// The largest ring in kilometres (about 162° of arc; the projection is cut at 170°).
    static let maximumDistance = 18_000.0
}

extension DataLayer.Content {
    /// The type's name in the wire form.
    public var type: String {
        switch self {
        case .choropleth: "choropleth"
        case .bivariateChoropleth: "bivariateChoropleth"
        case .densityContours: "densityContours"
        case .hexbin: "hexbin"
        case .boundingBoxes: "boundingBoxes"
        case .gridContours: "gridContours"
        case .gridRaster: "gridRaster"
        case .voronoi: "voronoi"
        case .valuedRoute: "valuedRoute"
        case .vectorArrows: "vectorArrows"
        case .spikes: "spikes"
        case .proportionalSymbols: "proportionalSymbols"
        case .distanceRings: "distanceRings"
        }
    }

    /// The number of observations (the centre of distance rings included).
    public var rowCount: Int {
        switch self {
        case .choropleth(let r, _): r.count
        case .bivariateChoropleth(let r, _, _, _): r.count
        case .densityContours(let r, _, _): r.count
        case .hexbin(let r, _, _): r.count
        case .boundingBoxes(let r): r.count
        case .gridContours(let g, _), .gridRaster(let g, _): g.values.count
        case .voronoi(let r): r.count
        case .valuedRoute(let r, _): r.count
        case .vectorArrows(let r, _): r.count
        case .spikes(let r, _): r.count
        case .proportionalSymbols(let r, _): r.count
        case .distanceRings(_, let r, _): r.count + 1
        }
    }

    var takesColor: Bool {
        switch self {
        case .boundingBoxes, .voronoi, .vectorArrows, .spikes, .proportionalSymbols, .distanceRings: true
        default: false
        }
    }

    /// Whether the data is drawn as symbols above every layer rather than as areas.
    var isSymbolic: Bool {
        switch self {
        case .valuedRoute, .vectorArrows, .spikes, .proportionalSymbols, .distanceRings, .boundingBoxes, .voronoi: true
        default: false
        }
    }

    var siteLabels: [String]? {
        switch self {
        case .spikes(let r, _), .proportionalSymbols(let r, _): r.compactMap(\.label)
        default: nil
        }
    }

    /// The waypoints of each route in order; routes in order of first appearance.
    var routes: [(String, [RouteWaypoint])] {
        guard case .valuedRoute(let rows, _) = self else { return [] }
        var names: [String] = []
        var byName: [String: [RouteWaypoint]] = [:]
        for row in rows {
            if byName[row.route] == nil { names.append(row.route) }
            byName[row.route, default: []].append(row)
        }
        return names.map { name in (name, byName[name]!.sorted { $0.order < $1.order }) }
    }
}

/// What became of the rows of a data layer.
public struct DataReceipt: Sendable, Equatable {
    public let type: String
    /// Rows of the declaration.
    public let rows: Int
    /// Rows that are visible or, for binned and smoothed types, that lie in the view.
    public let drawn: Int
    /// Rows outside the view.
    public let clipped: Int
    /// Regions drawn in the colour for missing data (counted in `drawn`).
    public let missing: Int
}
