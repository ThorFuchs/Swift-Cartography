// SPDX-License-Identifier: Apache-2.0
import CartographyCore

// The typed declaration surface of SC-R3 (docs/declarations.md), first slice (SC05).
// MapRequest is what an author writes (sparse, optional preset); MapSpec is the
// complete, expanded, immutable declaration the resolver consumes.

/// Output frame: finite positive size, one unit, uniform padding in that unit.
public struct MapFrame: Sendable, Equatable {
    /// The frame unit, written into the SVG size.
    public enum Unit: String, Sendable, Equatable { case pt, px }
    public let width: Double
    public let height: Double
    public let unit: Unit
    public let padding: Double

    /// A frame; throws when the size is not positive or the padding leaves no content area.
    public init(width: Double, height: Double, unit: Unit = .pt, padding: Double = 0) throws(MapError) {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { throw .invalid("frame size must be finite and positive") }
        guard padding.isFinite, padding >= 0, 2 * padding < min(width, height) else { throw .invalid("frame padding must leave a positive content area") }
        self.width = width
        self.height = height
        self.unit = unit
        self.padding = padding
    }
}

/// A typed reference to a catalog feature: exact identity or a qualified alias.
/// Aliases resolve against admitted identifiers only; no name matching.
public struct FeatureRef: Sendable, Hashable, CustomStringConvertible {
    /// The identifier system a reference uses.
    public enum Namespace: String, Sendable, Hashable, CaseIterable {
        /// The stable catalog identity, e.g. `natural-earth/admin0:1159320379`.
        case featureID
        /// ISO 3166-1 alpha-2 as admitted (`ISO_A2`); absent for units Natural Earth leaves at -99.
        case iso3166Alpha2 = "iso3166-1:alpha2"
        case iso3166Alpha3 = "iso3166-1:alpha3"
        /// Natural Earth's own map-unit code (`ADM0_A3`).
        case naturalEarthAdm0A3 = "naturalEarth:adm0A3"
    }
    /// The feature kind, as in the wire format (`admin0`, ...). Only `admin0` is admitted in SC05.
    public let kind: String
    public let namespace: Namespace
    public let value: String

    /// A reference to the feature of `kind` whose `namespace` value is `value`.
    public init(kind: String = "admin0", namespace: Namespace, value: String) {
        self.kind = kind
        self.namespace = namespace
        self.value = value
    }

    /// A country by ISO 3166-1 alpha-2 code.
    public static func admin0(iso3166Alpha2 code: String) -> FeatureRef { FeatureRef(namespace: .iso3166Alpha2, value: code) }
    /// A country by ISO 3166-1 alpha-3 code (Natural Earth leaves some at -99; use ``Namespace/naturalEarthAdm0A3`` then).
    public static func admin0(iso3166Alpha3 code: String) -> FeatureRef { FeatureRef(namespace: .iso3166Alpha3, value: code) }

    public var description: String { "\(kind) \(namespace.rawValue)=\(value)" }
}

/// An explicit geographic interval. `crossesAntimeridian` must be declared, never guessed.
public struct BoundsSpec: Sendable, Equatable {
    /// How the longitude interval is read.
    public enum LongitudeMode: String, Sendable, Equatable { case normal, crossesAntimeridian, allLongitudes }
    public let west: Double, south: Double, east: Double, north: Double
    public let longitudeMode: LongitudeMode

    /// An interval in degrees; throws on values out of range or a west/east order that contradicts `longitudeMode`.
    public init(west: Double, south: Double, east: Double, north: Double, longitudeMode: LongitudeMode = .normal) throws(MapError) {
        for v in [west, south, east, north] where !v.isFinite { throw .invalid("bounds must be finite") }
        guard (-180...180).contains(west), (-180...180).contains(east) else { throw .invalid("bounds longitude outside [-180, 180]") }
        guard (-90...90).contains(south), (-90...90).contains(north), south < north else { throw .invalid("bounds latitude must satisfy -90 <= south < north <= 90") }
        switch longitudeMode {
        case .normal: guard west < east else { throw .invalid("normal bounds need west < east; declare crossesAntimeridian explicitly") }
        case .crossesAntimeridian: guard west > east else { throw .invalid("crossesAntimeridian bounds need west > east") }
        case .allLongitudes: guard west == -180, east == 180 else { throw .invalid("allLongitudes bounds use west -180 and east 180") }
        }
        self.west = west
        self.south = south
        self.east = east
        self.north = north
        self.longitudeMode = longitudeMode
    }

    /// Longitude span in degrees.
    public var longitudeSpan: Double { west < east ? east - west : east - west + 360 }
    /// Mid longitude, wrapped to [-180, 180].
    public var centerLongitude: Double {
        var c = west + longitudeSpan / 2
        if c > 180 { c -= 360 }
        return c
    }
}

/// What the map is about.
public enum Subject: Sendable {
    case world
    case features([FeatureRef])
    case bounds(BoundsSpec)
    case geometry(GeoGeometry)
}

/// The view: what part of the Earth the frame shows.
public enum Extent: Sendable, Equatable {
    case world
    case fitSubject
    case bounds(BoundsSpec)
    case hemisphere(center: GeoCoordinate)
    /// The whole world as two hemispheres side by side, split along `dividingMeridian`
    /// and its antimeridian (west hemisphere left). Each half of the frame is one
    /// hemisphere map; the projection must be `automatic`.
    case twinHemispheres(dividingMeridian: Double)
    /// Around the data layer with some room: the world when the data spans more than 200° of
    /// longitude. Needs ``MapRequest/data``.
    case fitData
}

/// How the subject differs from its context.
public enum FocusMode: String, Sendable, Equatable { case none, isolate, highlight }

/// The projections qualified by SC02 and SC06. Others in declarations.md are rejected until admitted.
public enum ProjectionRequest: Sendable, Equatable {
    /// The resolver chooses among admitted profiles by goal and extent and records its choice.
    case automatic(goal: ProjectionGoal)
    case equalEarth(centralMeridian: Double)
    case equirectangular(centralMeridian: Double)
    case orthographic(center: GeoCoordinate)
    /// Natural Earth I: compromise world projection.
    case naturalEarth1(centralMeridian: Double)
    /// Albers conic equal-area. `standardParallels` nil: one sixth of the view's latitude
    /// span inside its south and north edges. `centralMeridian` nil: the view's centre.
    case albers(standardParallels: [Double]?, centralMeridian: Double?)
    /// Lambert azimuthal equal-area centred on `center` (polar and regional maps).
    case azimuthalEqualArea(center: GeoCoordinate)
    /// Azimuthal equidistant: distances and directions from `center` are true.
    case azimuthalEquidistant(center: GeoCoordinate)
}

/// A projection chosen by purpose instead of by name.
public enum ProjectionGoal: String, Sendable, Equatable {
    /// World: Equal Earth. Regional: orthographic centred on the view when it spans at most
    /// 120° of longitude and 90° of latitude, else Equal Earth centred on the view.
    case reference
    /// Orthographic centred on the subject (or 0°, 0° for the world).
    case globe
    /// Area-true maps for thematic use. World: Equal Earth. A view reaching beyond 85° or
    /// centred beyond 60°: azimuthal equal-area (on the pole when it touches one).
    /// A view wider than 200°: Equal Earth on the view. Otherwise a view centred
    /// between 15° and 60° and at least as wide as tall: Albers conic with
    /// one-sixth parallels; any other view: azimuthal equal-area on its centre.
    case equalArea
}

/// A paint: sRGB `#RRGGBB` or none.
public enum Paint: Sendable, Equatable, CustomStringConvertible {
    case none
    case rgb(UInt8, UInt8, UInt8)

    /// A paint from `#RRGGBB` or `none`.
    public init(hex: String) throws(MapError) {
        if hex == "none" { self = .none; return }
        let digits = Array(hex.utf8)
        guard digits.count == 7, digits[0] == UInt8(ascii: "#"),
              let v = UInt32(String(decoding: digits[1...], as: UTF8.self), radix: 16) else { throw .invalid("paint \(hex) is not #RRGGBB or none") }
        self = .rgb(UInt8(v >> 16), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }

    public var description: String {
        switch self {
        case .none: "none"
        case .rgb(let r, let g, let b): "#" + [r, g, b].map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
        }
    }
}

/// Explicit static draw attributes. Unset fields come from the theme role.
public struct LayerStyle: Sendable, Equatable {
    public var fill: Paint?
    public var stroke: Paint?
    public var strokeWidth: Double?
    public var opacity: Double?
    public var markerSize: Double?
    public var focusFill: Paint?
    public var focusStroke: Paint?
    /// `politicalClasses`: fill countries by Natural Earth's adjacency colour classes (MAPCOLOR7), not by data.
    public var coloring: Coloring?

    /// How country areas are filled.
    public enum Coloring: String, Sendable, Equatable { case neutral, politicalClasses }

    /// A style; `nil` members take the theme's value.
    public init(fill: Paint? = nil, stroke: Paint? = nil, strokeWidth: Double? = nil, opacity: Double? = nil,
                markerSize: Double? = nil, focusFill: Paint? = nil, focusStroke: Paint? = nil, coloring: Coloring? = nil) {
        self.fill = fill
        self.stroke = stroke
        self.strokeWidth = strokeWidth
        self.opacity = opacity
        self.markerSize = markerSize
        self.focusFill = focusFill
        self.focusStroke = focusStroke
        self.coloring = coloring
    }

    public static let inherit = LayerStyle()
}

/// Catalog roles of declarations.md §2.1: the nine baseline roles and, since SC09,
/// the boundary companions (land boundaries between map units and disputed or claimed lines).
public enum CatalogRole: String, Sendable, Equatable, CaseIterable {
    case countries, populatedPlaces, land, coastlines, rivers, lakes, elevationPoints, airports, ports
    /// Natural Earth admin-0 boundary lines on land (international, disputed, line of control, ...).
    case boundaries
    /// Natural Earth admin-0 claim, breakaway and reference lines of disputed areas.
    case disputedBoundaries
}

/// One composition unit (declarations.md §5).
public struct LayerSpec: Sendable {
    /// Where a layer's features come from.
    public enum Source: Sendable, Equatable {
        case catalog(CatalogRole)
        case subject
        case input(String)
    }
    /// Which catalog features a layer keeps.
    public enum Selection: String, Sendable, Equatable { case all, subjectOnly }
    /// Whether a layer without features is an error or a diagnostic.
    public enum Requirement: String, Sendable, Equatable { case required, optional }
    /// How features are drawn.
    public enum Portrayal: String, Sendable, Equatable { case area, line, point }

    /// How a layer appears in a map legend.
    public enum Legend: Sendable, Equatable {
        /// Listed under its default name (the role, `Subject`, or the input id).
        case automatic
        /// Not listed.
        case hidden
        /// Listed under this text.
        case label(String)
    }

    public let id: String
    public let source: Source
    public let selection: Selection
    /// Typed catalog filter (declarations.md §5.1); nil keeps every selected feature.
    public let filter: LayerFilter?
    public let requirement: Requirement
    public let portrayal: Portrayal
    public let style: LayerStyle
    public let labels: LayerLabelPolicy
    /// The layer's legend entry; only drawn when the map has a legend decoration.
    public let legend: Legend

    /// A layer; throws on an empty id, a selection the source cannot honour or a filter its role does not admit.
    public init(id: String, source: Source, selection: Selection = .all, requirement: Requirement = .required,
                portrayal: Portrayal, style: LayerStyle = .inherit, labels: LayerLabelPolicy = .inherit,
                filter: LayerFilter? = nil, legend: Legend = .automatic) throws(MapError) {
        guard !id.isEmpty else { throw .invalid("layer id must not be empty") }
        if selection == .subjectOnly, case .input = source { throw .invalid("layer \(id): subjectOnly applies to catalog layers") }
        if let filter {
            guard case .catalog(let role) = source else { throw .invalid("layer \(id): filters apply to catalog layers") }
            do {
                self.filter = try filter.validated(for: role)
            } catch {
                if case .invalid(let message) = error { throw .invalid("layer \(id): \(message)") }
                throw error
            }
        } else {
            self.filter = nil
        }
        if case .label(let text) = legend, text.allSatisfy(\.isWhitespace) { throw .invalid("layer \(id): legend label must not be empty") }
        self.id = id
        self.source = source
        self.selection = selection
        self.requirement = requirement
        self.portrayal = portrayal
        self.style = style
        self.labels = labels
        self.legend = legend
    }

    /// The text a legend lists the layer under; nil when hidden.
    public var legendText: String? {
        switch legend {
        case .hidden: return nil
        case .label(let text): return text
        case .automatic:
            switch source {
            case .subject: return "Subject"
            case .input(let id): return id
            case .catalog(let role):
                return switch role {
                case .countries: "Countries"
                case .populatedPlaces: "Populated places"
                case .land: "Land"
                case .coastlines: "Coastline"
                case .rivers: "Rivers"
                case .lakes: "Lakes"
                case .elevationPoints: "Elevations"
                case .airports: "Airports"
                case .ports: "Ports"
                case .boundaries: "Boundaries"
                case .disputedBoundaries: "Disputed boundaries"
                }
            }
        }
    }
}

/// A versioned theme. SC05 admits `reference` and `politicalAtlas`, version 1.
public struct ThemeRef: Sendable, Equatable {
    public let id: String
    public let version: Int
    /// A theme reference.
    public init(id: String, version: Int) { self.id = id; self.version = version }
    public static let reference = ThemeRef(id: "reference", version: 1)
    public static let politicalAtlas = ThemeRef(id: "politicalAtlas", version: 1)
}

/// Whether the map draws labels.
public enum LabelMode: String, Sendable, Equatable { case on, off }

/// The map's label policy (declarations.md §6). Locale selects names only; it never
/// selects boundaries, worldview or geometry.
public struct LabelPolicy: Sendable, Equatable {
    /// How many labels the placement admits by rank.
    public enum Density: String, Sendable, Equatable, CaseIterable { case low, normal, high }

    public let mode: LabelMode
    /// BCP 47 tag of the requested name language; `nil` uses the provider's original label.
    public let locale: String?
    /// Tried in order after `locale`; the provider's original label is always the last resort.
    public let fallbackLocales: [String]
    public let density: Density
    /// Extra clearance around every label box and point marker, in frame units.
    public let padding: Double
    /// Author-supplied label text for catalog features; wins over every catalog name.
    public let overrides: [LabelOverride]

    /// A policy; throws on malformed language tags, padding outside 0–20 or repeated overrides.
    public init(mode: LabelMode = .on, locale: String? = nil, fallbackLocales: [String] = [], density: Density = .normal,
                padding: Double = 2, overrides: [LabelOverride] = []) throws(MapError) {
        if mode == .off, locale != nil || !fallbackLocales.isEmpty || !overrides.isEmpty {
            throw .invalid("labels off takes no locale, fallbacks or overrides")
        }
        for tag in [locale].compactMap({ $0 }) + fallbackLocales where !LanguageTag.isWellFormed(tag) {
            throw .invalid("\(tag) is not a well-formed BCP 47 language tag")
        }
        guard padding.isFinite, (0...20).contains(padding) else { throw .invalid("label padding must be in [0, 20]") }
        var seen = Set<FeatureRef>()
        for o in overrides where !seen.insert(o.ref).inserted { throw .invalid("label override for \(o.ref) repeated") }
        self.mode = mode
        self.locale = locale
        self.fallbackLocales = fallbackLocales
        self.density = density
        self.padding = padding
        self.overrides = overrides
    }

    public static let off = try! LabelPolicy(mode: .off)
    /// Labels on, with the given languages and density.
    public static func on(locale: String? = nil, fallbackLocales: [String] = [], density: Density = .normal) throws(MapError) -> LabelPolicy {
        try LabelPolicy(mode: .on, locale: locale, fallbackLocales: fallbackLocales, density: density)
    }
}

/// Label text an author supplies for one catalog feature (a correction, a local form, an exonym).
public struct LabelOverride: Sendable, Equatable {
    public let ref: FeatureRef
    public let text: String
    /// An override; throws when `text` is empty or only whitespace.
    public init(ref: FeatureRef, text: String) throws(MapError) {
        guard !text.isEmpty, !text.allSatisfy(\.isWhitespace) else { throw .invalid("label override for \(ref) is empty") }
        self.ref = ref
        self.text = text
    }
}

/// Per-layer label choice. `inherit` labels the roles that have a label class in SC05b
/// (countries, populated places, elevation points, subject areas, author points with text).
public struct LayerLabelPolicy: Sendable, Equatable {
    /// Whether the layer follows the map's label policy.
    public enum Mode: String, Sendable, Equatable { case inherit, on, off }
    /// A token of the label text.
    public enum Field: String, Sendable, Equatable { case name, elevation, iata }
    public let mode: Mode
    /// Ordered label tokens; `elevation` needs elevation points, `iata` airports. An absent value is skipped and counted.
    public let fields: [Field]

    /// A layer policy; `fields` start with `name` and do not repeat.
    public init(mode: Mode = .inherit, fields: [Field] = [.name]) throws(MapError) {
        guard !fields.isEmpty else { throw .invalid("label fields must not be empty") }
        guard fields.first == .name else { throw .invalid("label fields start with name") }
        guard Set(fields).count == fields.count else { throw .invalid("label fields repeated") }
        self.mode = mode
        self.fields = fields
    }

    public static let inherit = try! LayerLabelPolicy()
    public static let off = try! LayerLabelPolicy(mode: .off)
}

/// Minimal BCP 47 syntax (language[-script][-region]) and name-key matching.
public enum LanguageTag {
    /// Whether `tag` has the form language[-script][-region] (2–3 letter language).
    public static func isWellFormed(_ tag: String) -> Bool {
        let parts = tag.split(separator: "-", omittingEmptySubsequences: false)
        guard let lang = parts.first, (2...3).contains(lang.count), lang.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        for part in parts.dropFirst() {
            guard (2...8).contains(part.count), part.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return false }
        }
        return true
    }

    /// The pack keys to try for a requested tag, most specific first: the exact tag,
    /// Chinese script by region (TW, HK, MO → Hant; otherwise Hans), then the language.
    public static func candidates(_ tag: String) -> [String] {
        let parts = tag.split(separator: "-").map(String.init)
        let lang = parts[0].lowercased()
        var out = [tag]
        if lang == "zh" {
            let script = parts.dropFirst().first { $0.count == 4 }?.capitalized
            let region = parts.dropFirst().first { $0.count == 2 || $0.count == 3 }?.uppercased()
            let s = script ?? (["TW", "HK", "MO"].contains(region ?? "") ? "Hant" : "Hans")
            out.append("zh-\(s)")
        } else {
            out.append(lang)
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}

/// Generated decorations, drawn in declared order (background first, outline last).
public enum Decoration: Sendable, Equatable {
    /// Paints the visible Earth (the sphere or the frame for a window) with the theme's water paint.
    case water
    case graticule(longitudeStep: Double, latitudeStep: Double)
    /// The outline of the visible Earth (sphere edge).
    case sphereOutline
    /// A small orthographic globe in a corner, centred on the view, with the
    /// view's extent outlined. Only for windows (bounds or fitSubject extents).
    case locatorInset(corner: InsetCorner, diameter: Double, margin: Double)
    /// A key to the drawn layers in a frame corner: one swatch per listed layer
    /// (see ``LayerSpec/Legend``), drawn as the layer is drawn, with an optional title.
    /// Labels keep clear of it; it never shares a corner with a locator inset.
    case legend(corner: InsetCorner, title: String?)
}

/// The frame corner of a locator inset.
public enum InsetCorner: String, Sendable, Equatable, CaseIterable { case topLeft, topRight, bottomLeft, bottomRight }

/// A preset reference: S01, S02, S03, S04, S07, S08, S09, S11, S12 or S19 at version 1.
public struct PresetRef: Sendable, Equatable {
    public let id: String
    public let version: Int
    /// A preset reference.
    public init(id: String, version: Int) { self.id = id; self.version = version }
}

/// What an author writes. Omitted fields come from the preset; `layers: []` means no layers.
public struct MapRequest: Sendable {
    public var schemaVersion: Int = 1
    public var preset: PresetRef?
    public var subject: Subject?
    public var extent: Extent?
    public var focus: FocusMode?
    public var projection: ProjectionRequest?
    public var layers: [LayerSpec]?
    public var frame: MapFrame
    public var theme: ThemeRef?
    public var labels: LabelPolicy?
    public var decorations: [Decoration]?
    /// Observations drawn over the layers, with their own legend.
    public var data: DataLayer?

    /// A request; only `frame` is required.
    public init(preset: PresetRef? = nil, subject: Subject? = nil, extent: Extent? = nil, focus: FocusMode? = nil,
                projection: ProjectionRequest? = nil, layers: [LayerSpec]? = nil, frame: MapFrame,
                theme: ThemeRef? = nil, labels: LabelPolicy? = nil, decorations: [Decoration]? = nil,
                data: DataLayer? = nil) {
        self.preset = preset
        self.subject = subject
        self.extent = extent
        self.focus = focus
        self.projection = projection
        self.layers = layers
        self.frame = frame
        self.theme = theme
        self.labels = labels
        self.decorations = decorations
        self.data = data
    }
}

/// The complete declaration after preset expansion. Every field is explicit.
public struct MapSpec: Sendable {
    public let schemaVersion: Int
    public let preset: PresetRef?
    public let subject: Subject
    public let extent: Extent
    public let focus: FocusMode
    public let projection: ProjectionRequest
    public let layers: [LayerSpec]
    public let frame: MapFrame
    public let theme: ThemeRef
    public let labels: LabelPolicy
    public let decorations: [Decoration]
    public let data: DataLayer?
}

/// Declaration and resolution errors. Nothing is silently substituted.
public enum MapError: Error, Sendable, Equatable, CustomStringConvertible {
    case invalid(String)
    case unsupported(String)
    case wire(path: String, reason: String)
    case missingCatalog(role: String)
    case featureNotFound(FeatureRef)
    case ambiguousFeature(FeatureRef, matches: Int)
    case emptyResult(String)
    case catalog(String)

    public var description: String {
        switch self {
        case .invalid(let s): "invalid declaration: \(s)"
        case .unsupported(let s): "not supported yet: \(s)"
        case .wire(let path, let reason): "\(path): \(reason)"
        case .missingCatalog(let role): "required layer role \(role) is not available in the bound catalog"
        case .featureNotFound(let ref): "no feature for \(ref)"
        case .ambiguousFeature(let ref, let n): "\(ref) matches \(n) features"
        case .emptyResult(let s): s
        case .catalog(let s): "catalog: \(s)"
        }
    }
}
