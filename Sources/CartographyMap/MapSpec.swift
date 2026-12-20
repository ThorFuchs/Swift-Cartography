// SPDX-License-Identifier: Apache-2.0
import CartographyCore

// The typed declaration surface of SC-R3 (docs/declarations.md), first slice (SC05).
// MapRequest is what an author writes (sparse, optional preset); MapSpec is the
// complete, expanded, immutable declaration the resolver consumes.

/// Output frame: finite positive size, one unit, uniform padding in that unit.
public struct MapFrame: Sendable, Equatable {
    public enum Unit: String, Sendable, Equatable { case pt, px }
    public let width: Double
    public let height: Double
    public let unit: Unit
    public let padding: Double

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

    public init(kind: String = "admin0", namespace: Namespace, value: String) {
        self.kind = kind
        self.namespace = namespace
        self.value = value
    }

    public static func admin0(iso3166Alpha2 code: String) -> FeatureRef { FeatureRef(namespace: .iso3166Alpha2, value: code) }
    public static func admin0(iso3166Alpha3 code: String) -> FeatureRef { FeatureRef(namespace: .iso3166Alpha3, value: code) }

    public var description: String { "\(kind) \(namespace.rawValue)=\(value)" }
}

/// An explicit geographic interval. `crossesAntimeridian` must be declared, never guessed.
public struct BoundsSpec: Sendable, Equatable {
    public enum LongitudeMode: String, Sendable, Equatable { case normal, crossesAntimeridian, allLongitudes }
    public let west: Double, south: Double, east: Double, north: Double
    public let longitudeMode: LongitudeMode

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
}

/// How the subject differs from its context.
public enum FocusMode: String, Sendable, Equatable { case none, isolate, highlight }

/// The projections qualified by SC02. Others in declarations.md are rejected until admitted.
public enum ProjectionRequest: Sendable, Equatable {
    /// The resolver chooses among admitted profiles by goal and extent and records its choice.
    case automatic(goal: ProjectionGoal)
    case equalEarth(centralMeridian: Double)
    case equirectangular(centralMeridian: Double)
    case orthographic(center: GeoCoordinate)
}

public enum ProjectionGoal: String, Sendable, Equatable {
    /// World: Equal Earth. Regional: orthographic centred on the view when it spans at most
    /// 120° of longitude and 90° of latitude, else Equal Earth centred on the view.
    case reference
    /// Orthographic centred on the subject (or 0°, 0° for the world).
    case globe
}

/// A paint: sRGB `#RRGGBB` or none.
public enum Paint: Sendable, Equatable, CustomStringConvertible {
    case none
    case rgb(UInt8, UInt8, UInt8)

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

    public enum Coloring: String, Sendable, Equatable { case neutral, politicalClasses }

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

/// Catalog roles of declarations.md §2.1 (the nine baseline roles).
public enum CatalogRole: String, Sendable, Equatable, CaseIterable {
    case countries, populatedPlaces, land, coastlines, rivers, lakes, elevationPoints, airports, ports
}

/// One composition unit (declarations.md §5).
public struct LayerSpec: Sendable {
    public enum Source: Sendable, Equatable {
        case catalog(CatalogRole)
        case subject
        case input(String)
    }
    public enum Selection: String, Sendable, Equatable { case all, subjectOnly }
    public enum Requirement: String, Sendable, Equatable { case required, optional }
    public enum Portrayal: String, Sendable, Equatable { case area, line, point }

    public let id: String
    public let source: Source
    public let selection: Selection
    public let requirement: Requirement
    public let portrayal: Portrayal
    public let style: LayerStyle

    public init(id: String, source: Source, selection: Selection = .all, requirement: Requirement = .required,
                portrayal: Portrayal, style: LayerStyle = .inherit) throws(MapError) {
        guard !id.isEmpty else { throw .invalid("layer id must not be empty") }
        if selection == .subjectOnly, case .input = source { throw .invalid("layer \(id): subjectOnly applies to catalog layers") }
        self.id = id
        self.source = source
        self.selection = selection
        self.requirement = requirement
        self.portrayal = portrayal
        self.style = style
    }
}

/// A versioned theme. SC05 admits `reference` and `politicalAtlas`, version 1.
public struct ThemeRef: Sendable, Equatable {
    public let id: String
    public let version: Int
    public init(id: String, version: Int) { self.id = id; self.version = version }
    public static let reference = ThemeRef(id: "reference", version: 1)
    public static let politicalAtlas = ThemeRef(id: "politicalAtlas", version: 1)
}

/// Label policy. Label placement (font metrics, collision) is SC05b: `on` is rejected until then.
public enum LabelMode: String, Sendable, Equatable { case on, off }

/// Generated decorations, drawn in declared order (background first, outline last).
public enum Decoration: Sendable, Equatable {
    /// Paints the visible Earth (the sphere or the frame for a window) with the theme's water paint.
    case water
    case graticule(longitudeStep: Double, latitudeStep: Double)
    /// The outline of the visible Earth (sphere edge).
    case sphereOutline
}

/// A preset reference: S01, S02, S07, S09 or S11 at version 1 in SC05.
public struct PresetRef: Sendable, Equatable {
    public let id: String
    public let version: Int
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
    public var labels: LabelMode?
    public var decorations: [Decoration]?

    public init(preset: PresetRef? = nil, subject: Subject? = nil, extent: Extent? = nil, focus: FocusMode? = nil,
                projection: ProjectionRequest? = nil, layers: [LayerSpec]? = nil, frame: MapFrame,
                theme: ThemeRef? = nil, labels: LabelMode? = nil, decorations: [Decoration]? = nil) {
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
    public let labels: LabelMode
    public let decorations: [Decoration]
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
