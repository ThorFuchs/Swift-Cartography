// SPDX-License-Identifier: Apache-2.0

/// Draw attributes after theme and layer overrides are applied.
public struct ResolvedStyle: Sendable, Equatable {
    /// The colour of areas and markers. Setting it removes ``pattern``.
    public var fill: Paint { didSet { pattern = nil } }
    public var stroke: Paint
    public var strokeWidth: Double
    public var opacity: Double
    public var markerSize: Double
    /// Stroke dash pattern in frame units (dash, gap, ...); empty draws a solid line.
    public var dash: [Double] = []
    /// What areas are filled with in place of ``fill``, if anything.
    public internal(set) var pattern: MapFill?
}

/// A theme definition: semantic role styles, decoration paints and an optional
/// adjacency palette. Colours are cartographic defaults, not data encodings.
struct ThemeDefinition: Sendable {
    var roles: [CatalogRole: ResolvedStyle]
    var subject: ResolvedStyle
    var input: [LayerSpec.Portrayal: ResolvedStyle]
    var water: Paint
    var graticule: ResolvedStyle
    var sphereOutline: ResolvedStyle
    var focusFill: Paint
    var focusStroke: Paint
    /// Natural Earth MAPCOLOR7 classes 1...7 (neighbouring map units differ).
    var politicalClasses: [Paint]
    /// Gradients and patterns of the classes and of the focus; areas without one take their colour.
    var classPatterns: [MapFill?] = []
    var focusPattern: MapFill?
    /// The legend panel and its text.
    var legendPanel = ResolvedStyle(fill: .rgb(0xFF, 0xFF, 0xFF), stroke: .rgb(0xB4, 0xB0, 0xA6), strokeWidth: 0.5, opacity: 0.92, markerSize: 0)
    var legendText: Paint = .rgb(0x2B, 0x2B, 0x2B)
    /// The colours of map names and of the rings around them, markers and insets.
    var labels = LabelPaints()
    /// The colours of data marks and scales.
    var data = DataPalette()
    /// What the whole frame is filled with below the map; `.none` leaves the page as it is.
    var page: Paint = .none
    /// Set in the refined finish.
    var refinement: Refinement?
    /// The colours of values along a line in the refined finish.
    var refinedLineScale: [Paint] = []

    struct LabelPaints: Sendable {
        var ink: Paint = .rgb(0x2B, 0x2B, 0x2B)
        var subject: Paint = .rgb(0x3A, 0x33, 0x2B)
        var country: Paint = .rgb(0x5A, 0x52, 0x48)
        var peak: Paint = .rgb(0x5A, 0x3B, 0x1E)
        var pointOfInterest: Paint = .rgb(0x33, 0x3A, 0x5C)
        var input: Paint = .rgb(0x8A, 0x1F, 0x2D)
        var halo: Paint = .rgb(0xFF, 0xFF, 0xFF)
    }

    static func resolve(_ ref: ThemeRef) throws(MapError) -> ThemeDefinition {
        switch (ref.id, ref.version) {
        case ("reference", 1): return .reference
        case ("politicalAtlas", 1): return .politicalAtlas
        default: throw .unsupported("theme \(ref.id) version \(ref.version) (admitted: reference, politicalAtlas at version 1)")
        }
    }

    private static func rgb(_ hex: UInt32) -> Paint { .rgb(UInt8(hex >> 16), UInt8((hex >> 8) & 0xFF), UInt8(hex & 0xFF)) }

    private static func style(fill: Paint = .none, stroke: Paint = .none, width: Double = 0, opacity: Double = 1, marker: Double = 0,
                              dash: [Double] = []) -> ResolvedStyle {
        ResolvedStyle(fill: fill, stroke: stroke, strokeWidth: width, opacity: opacity, markerSize: marker, dash: dash)
    }

    static let reference: ThemeDefinition = {
        let land = rgb(0xF3F0E8), border = rgb(0x8C877D), water = rgb(0xD6E6F0), waterLine = rgb(0x5E8FB4)
        return ThemeDefinition(
            roles: [
                .land: style(fill: land),
                .countries: style(fill: land, stroke: border, width: 0.5),
                .coastlines: style(stroke: rgb(0x6F7F8A), width: 0.6),
                .rivers: style(stroke: waterLine, width: 0.6),
                .lakes: style(fill: water, stroke: waterLine, width: 0.4),
                .populatedPlaces: style(fill: rgb(0x2B2B2B), stroke: rgb(0xFFFFFF), width: 0.5, marker: 2.2),
                .elevationPoints: style(fill: rgb(0x7A5230), stroke: rgb(0xFFFFFF), width: 0.5, marker: 2.2),
                .airports: style(fill: rgb(0x4B4F8C), stroke: rgb(0xFFFFFF), width: 0.5, marker: 2.2),
                .ports: style(fill: rgb(0x1F6F78), stroke: rgb(0xFFFFFF), width: 0.5, marker: 2.2),
                .boundaries: style(stroke: rgb(0x6B6459), width: 0.7),
                .disputedBoundaries: style(stroke: rgb(0x6B6459), width: 0.7, dash: [2.5, 2]),
            ],
            subject: style(fill: land, stroke: border, width: 0.8),
            input: [.area: style(fill: rgb(0xE8D9B0), stroke: rgb(0x7D6A3A), width: 0.8),
                    .line: style(stroke: rgb(0xB23A48), width: 1.4),
                    .point: style(fill: rgb(0xB23A48), stroke: rgb(0xFFFFFF), width: 0.8, marker: 3.5)],
            water: water,
            graticule: style(stroke: rgb(0xB4C7D4), width: 0.4),
            sphereOutline: style(stroke: rgb(0x7D909C), width: 0.8),
            focusFill: rgb(0xE07B39), focusStroke: rgb(0x8C3B12),
            politicalClasses: [])
    }()

    static let politicalAtlas: ThemeDefinition = {
        var t = reference
        t = ThemeDefinition(
            roles: t.roles.merging([.countries: style(fill: rgb(0xF3F0E8), stroke: rgb(0xFFFFFF), width: 0.4)]) { $1 },
            subject: t.subject, input: t.input, water: t.water, graticule: t.graticule, sphereOutline: t.sphereOutline,
            focusFill: t.focusFill, focusStroke: t.focusStroke,
            politicalClasses: [rgb(0xE8C9A0), rgb(0xC9DDB0), rgb(0xF2E39B), rgb(0xD9C2DE),
                               rgb(0xF4B9A8), rgb(0xB9D3E8), rgb(0xD8D0B8)])
        return t
    }()
}
