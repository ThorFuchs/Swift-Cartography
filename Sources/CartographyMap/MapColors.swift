// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The few colours of a document that a whole map is drawn in, in place of those of its theme.
///
/// Land, water, borders, names, legends and the scales of data maps are mixed from them. The theme still
/// says what is coloured, such as the political classes of `politicalAtlas`. A layer style, a data colour or
/// the colours of a scale in the map itself win.
public struct MapColors: Sendable, Equatable {
    /// Page and land.
    public var background: Paint?
    /// Names and legends.
    public var ink: Paint?
    /// Borders and coastlines.
    public var line: Paint?
    /// Focus, author features and the marks of data maps; without it, the first of ``palette``.
    public var accent: Paint?
    /// Categories, in order; also the second colour of diverging and bivariate scales.
    public var palette: [Paint]
    /// A gradient or pattern for the colour of ``palette`` at the same place, or nil. The classes of a political
    /// map, author areas and the focus have them; names, lines, markers and the scales of data maps never do.
    public var fills: [MapFill?]

    /// Colours for a map; what is nil or empty follows from the others. `Paint.none` counts as nil.
    public init(background: Paint? = nil, ink: Paint? = nil, line: Paint? = nil, accent: Paint? = nil, palette: [Paint] = [],
                fills: [MapFill?] = []) {
        func set(_ p: Paint?) -> Paint? { p == Paint.none ? nil : p }
        self.background = set(background)
        self.ink = set(ink)
        self.line = set(line)
        self.accent = set(accent)
        let kept = palette.indices.filter { palette[$0] != .none }
        self.palette = kept.map { palette[$0] }
        self.fills = kept.map { $0 < fills.count ? fills[$0] : nil }
    }

    /// Whether nothing is set.
    public var isEmpty: Bool { background == nil && ink == nil && line == nil && accent == nil && palette.isEmpty }
}

extension Paint {
    /// Relative luminance (WCAG 2); 0 for `.none`.
    var luminance: Double {
        guard case .rgb(let r, let g, let b) = self else { return 0 }
        func linear(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// Contrast with `other` (WCAG 2), from 1 to 21.
    func contrast(with other: Paint) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// This colour moved towards `ink` until it reaches `ratio` on every one of `grounds`; `ink` when nothing does.
    func readable(on grounds: [Paint], ink: Paint, ratio: Double) -> Paint {
        for step in 0..<20 {
            let c = OKLab.mix(self, ink, Double(step) / 20)
            if grounds.allSatisfy({ c.contrast(with: $0) >= ratio }) { return c }
        }
        return ink
    }

    /// Whether a reader sees it as blue: the usual colour of water.
    var isBlue: Bool {
        let lab = OKLab.from(self)
        return lab.z < -0.06 && -lab.z > abs(lab.y)
    }
}

extension ThemeDefinition {
    /// This theme in `colors`. `showsData` keeps the water grey where blue is the colour of the data.
    func styled(by colors: MapColors, showsData: Bool) -> ThemeDefinition {
        let white = Paint.rgb(0xFF, 0xFF, 0xFF), black = Paint.rgb(0x14, 0x14, 0x16)
        // A missing background or ink is the one that suits the other.
        let paper = colors.background ?? (colors.ink.map { $0.luminance > 0.4 ? black : white } ?? white)
        let ink = colors.ink ?? (labels.ink.contrast(with: paper) >= 4.5 ? labels.ink : white.contrast(with: paper) > black.contrast(with: paper) ? white : black)
        let accent = colors.accent ?? colors.palette.first ?? data.accent
        let palette = colors.palette.isEmpty ? [accent] : colors.palette
        func mix(_ a: Paint, _ b: Paint, _ share: Double) -> Paint { OKLab.mix(a, b, share) }

        // Water takes the blue of the document, else a shade of grey.
        let blue = ([accent] + colors.palette).first(where: \.isBlue)
        let water: Paint, waterLine: Paint
        if let blue, !(showsData && accent.isBlue) {
            (water, waterLine) = (mix(paper, blue, 0.16), mix(paper, blue, 0.6))
        } else {
            (water, waterLine) = (mix(paper, ink, 0.09), mix(paper, ink, 0.4))
        }
        let land = paper, grounds = [land, water]
        let border = colors.line.map { $0.contrast(with: land) >= 1.3 ? $0 : mix($0, ink, 0.2) } ?? mix(paper, ink, 0.4)
        let coast = mix(border, ink, 0.25)
        /// A mark that can be seen on land and water.
        func mark(_ c: Paint) -> Paint { c.readable(on: grounds, ink: ink, ratio: 3) }
        func word(_ c: Paint) -> Paint { c.readable(on: grounds, ink: ink, ratio: 4.5) }

        var roles = roles
        func restyle(_ role: CatalogRole, fill: Paint? = nil, stroke: Paint? = nil) {
            guard var style = roles[role] else { return }
            if style.fill != .none, let fill { style.fill = fill }
            if style.stroke != .none, let stroke { style.stroke = stroke }
            roles[role] = style
        }
        restyle(.land, fill: land)
        restyle(.countries, fill: land, stroke: politicalClasses.isEmpty ? border : paper)
        restyle(.coastlines, stroke: coast)
        restyle(.rivers, stroke: waterLine)
        restyle(.lakes, fill: water, stroke: waterLine)
        restyle(.boundaries, stroke: coast)
        restyle(.disputedBoundaries, stroke: coast)
        restyle(.populatedPlaces, fill: ink, stroke: paper)
        // Peaks, airports and ports stay apart from each other and from towns.
        for (i, role) in [CatalogRole.airports, .ports, .elevationPoints].enumerated() {
            restyle(role, fill: mark(mix(palette[i % palette.count], ink, 0.25)), stroke: paper)
        }

        func recolored(_ style: ResolvedStyle, fill: Paint? = nil, stroke: Paint? = nil) -> ResolvedStyle {
            var style = style
            if let fill { style.fill = fill }
            if let stroke { style.stroke = stroke }
            return style
        }
        var input = input
        input[.area] = input[.area].map { recolored($0, fill: mix(paper, accent, 0.25), stroke: mark(accent)) }
        let patterns = colors.fills.map { $0?.isDrawable == true ? $0 : nil }
        // The accent has the pattern of its place in the palette.
        let accentPattern = colors.palette.firstIndex(of: accent).flatMap { $0 < patterns.count ? patterns[$0] : nil }
        input[.area]?.pattern = accentPattern
        input[.line] = input[.line].map { recolored($0, stroke: mark(accent)) }
        input[.point] = input[.point].map { recolored($0, fill: mark(accent), stroke: paper) }

        // Seven tints that differ, also with a short palette.
        let shares = [0.34, 0.6, 0.2, 0.8, 0.45, 0.12, 0.7]
        let classes = politicalClasses.indices.map { mix(paper, palette[$0 % palette.count], shares[$0 / palette.count]) }

        var theme = ThemeDefinition(
            roles: roles, subject: recolored(subject, fill: land, stroke: border), input: input, water: water,
            graticule: recolored(graticule, stroke: mix(water, ink, 0.14)), sphereOutline: recolored(sphereOutline, stroke: coast),
            focusFill: accent, focusStroke: mix(accent, ink, 0.4), politicalClasses: classes)
        theme.page = colors.background ?? .none
        // Each pattern once; further classes are tints, or two of them would look the same.
        theme.classPatterns = Array(patterns.prefix(classes.count))
        theme.focusPattern = accentPattern
        theme.legendPanel = recolored(legendPanel, fill: paper, stroke: mix(paper, ink, 0.25))
        theme.legendText = word(ink)
        theme.labels = LabelPaints(ink: ink, subject: word(mix(ink, paper, 0.08)), country: word(mix(ink, paper, 0.25)), peak: word(mix(ink, paper, 0.15)),
                                   pointOfInterest: word(mix(palette[0], ink, 0.4)), input: word(accent), halo: paper)

        // The second colour is the one that differs most from the accent in hue.
        let hue = OKLab.from(accent)
        func distance(_ c: Paint) -> Double { let v = OKLab.from(c) - hue; return hypot(v.y, v.z) }
        let other = colors.palette.max { distance($0) < distance($1) }.flatMap { distance($0) > 0.08 ? $0 : nil } ?? mix(paper, ink, 0.6)
        theme.data = DataPalette(
            // From close to the page to beyond the accent: more is further from the page, in light and dark.
            sequential: [mix(paper, accent, 0.18), mix(paper, accent, 0.58), accent, mix(accent, ink, 0.5)],
            diverging: [mix(accent, ink, 0.4), mix(paper, accent, 0.6), mix(paper, ink, 0.06), mix(paper, other, 0.6), mix(other, ink, 0.4)],
            categorical: palette.map(mark), accent: mark(accent), ink: ink, edge: paper, missing: mix(paper, ink, 0.22),
            bivariateCorners: (mix(paper, ink, 0.08), other, accent, mix(mix(accent, other, 0.5), ink, 0.6)))
        return theme
    }
}
