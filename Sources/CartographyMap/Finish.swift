// SPDX-License-Identifier: Apache-2.0
import CartographyProjection
import Foundation

/// How a map is finished. What it shows, and where, is the same.
public enum MapFinish: String, Hashable, Sendable, CaseIterable {
    /// Fira Sans, fine dark outlines and a framed legend, in the colours of the map's theme. The default.
    case plain
    /// Inter, quiet land without dark outlines, larger names, a soft legend and rounded corners of the map.
    /// Data maps stand on neutral ground, so that only the data has colour. Without ``MapResolver/colors`` the
    /// map is drawn in ``MapColors/refined``.
    case refined
}

extension MapColors {
    /// The light colours of the refined finish.
    public static let refined = MapColors(background: .rgb(0xFF, 0xFF, 0xFF), ink: .rgb(0x1D, 0x1D, 0x1F), accent: .rgb(0x00, 0x88, 0xFF),
                                          palette: [.rgb(0x00, 0x88, 0xFF), .rgb(0xFF, 0x8D, 0x28), .rgb(0x34, 0xC7, 0x59), .rgb(0xCB, 0x30, 0xE0),
                                                    .rgb(0xFF, 0x2D, 0x55), .rgb(0x00, 0xC3, 0xD0), .rgb(0x61, 0x55, 0xF5), .rgb(0xAC, 0x7F, 0x5E)])
    /// The dark colours of the refined finish.
    public static let refinedDark = MapColors(background: .rgb(0x1C, 0x1C, 0x1E), ink: .rgb(0xF5, 0xF5, 0xF7), accent: .rgb(0x00, 0x91, 0xFF),
                                              palette: [.rgb(0x00, 0x91, 0xFF), .rgb(0xFF, 0x92, 0x30), .rgb(0x30, 0xD1, 0x58), .rgb(0xDB, 0x34, 0xF2),
                                                        .rgb(0xFF, 0x37, 0x5F), .rgb(0x00, 0xD2, 0xE0), .rgb(0x6D, 0x7C, 0xFF), .rgb(0xB7, 0x8A, 0x66)])
}

extension ThemeDefinition {
    /// The colours of the refined finish that no role of a theme has.
    struct Refinement: Sendable {
        /// The view's outline on a locator globe.
        var insetMark: Paint
        /// Names on the highlighted area.
        var onFocus: Paint
        /// Units, scales and distances.
        var quiet: Paint
        /// How round the corners of the map are.
        var cornerRadius = 12.0
    }

    /// The face that draws `face` in this finish.
    func face(_ face: LabelFontFace) -> LabelFontFace {
        guard refinement != nil else { return face }
        return face.weight >= 600 ? .interSemibold : .interRegular
    }

    /// This theme in `colors` with the refined finish. `data` is the content of the data layer, if any.
    func refined(by colors: MapColors, data content: DataLayer.Content?) -> ThemeDefinition {
        var theme = styled(by: colors, showsData: content != nil)
        let paper = theme.labels.halo, ink = theme.labels.ink, isDark = paper.luminance < 0.2
        let accent = colors.accent ?? colors.palette.first ?? theme.data.accent
        let blue = ([accent] + colors.palette).first(where: \.isBlue) ?? ink
        func mix(_ a: Paint, _ b: Paint, _ share: Double) -> Paint { OKLab.mix(a, b, share) }
        func line(_ stroke: Paint, _ width: Double, opacity: Double = 1, dash: [Double] = []) -> ResolvedStyle {
            ResolvedStyle(fill: .none, stroke: stroke, strokeWidth: width, opacity: opacity, markerSize: 0, dash: dash)
        }
        func area(_ fill: Paint, _ stroke: Paint, _ width: Double) -> ResolvedStyle {
            ResolvedStyle(fill: fill, stroke: stroke, strokeWidth: width, opacity: 1, markerSize: 0)
        }

        // Water is blue on a reference map; below data it is the page.
        let water = content != nil ? paper : mix(paper, blue, isDark ? 0.2 : 0.17)
        let land = mix(paper, ink, content != nil ? (isDark ? 0.17 : 0.075) : (isDark ? 0.15 : 0.025))
        let waterLine = mix(water, blue, content != nil ? 0.3 : 0.45)
        /// Whether the marks cover the land, so that borders have to show on every colour of the scale.
        let covers = switch content {
        case .gridRaster?, .gridContours?, .densityContours?, .hexbin?: true
        default: false
        }
        let border = covers ? line(ink, 0.6, opacity: 0.45) : content != nil ? line(paper, 0.9) : line(mix(land, ink, 0.3), 0.6)
        let coast = covers ? line(ink, 0.6, opacity: 0.45) : line(mix(land, content != nil ? ink : waterLine, content != nil ? 0.12 : 0.6), 0.5)
        // Coasts would run across the regions of a choropleth, whose borders are the ones to see.
        let regional = switch content {
        case .choropleth?, .bivariateChoropleth?: true
        default: false
        }
        let classed = !theme.politicalClasses.isEmpty
        theme.roles[.land] = area(land, .none, 0)
        theme.roles[.countries] = area(land, classed || content != nil ? paper : border.stroke, classed ? 0.8 : border.strokeWidth)
        theme.roles[.coastlines] = regional ? line(.none, 0) : coast
        // Rivers cross the land, which on a dark page is lighter than the water.
        theme.roles[.rivers] = line(content == nil && isDark ? mix(water, blue, 0.75) : waterLine, 0.8)
        theme.roles[.lakes] = area(water, waterLine, 0.4)
        theme.roles[.boundaries] = border
        theme.roles[.disputedBoundaries] = { var s = border; s.dash = [2.5, 2.5]; return s }()
        for role in [CatalogRole.populatedPlaces, .elevationPoints, .airports, .ports] {
            theme.roles[role]?.strokeWidth = 1
            theme.roles[role]?.markerSize = role == .populatedPlaces ? 2.4 : 3
        }
        theme.subject = area(mix(paper, accent, isDark ? 0.35 : 0.2), accent, 1.2)
        theme.input[.area]?.strokeWidth = 1.2
        theme.input[.line]?.strokeWidth = 2.6
        theme.input[.point]?.strokeWidth = 1.6
        theme.input[.point]?.markerSize = 4.4
        theme.water = water
        theme.graticule = line(mix(water, ink, 0.08), 0.5)
        theme.sphereOutline = line(mix(water, ink, 0.14), 0.6)
        theme.focusFill = accent
        theme.focusStroke = paper
        if classed {
            let shares = [isDark ? 0.36 : 0.3, isDark ? 0.6 : 0.55, 0.18]
            // No class takes the blue of the water.
            let others = colors.palette.filter { $0 != blue }, palette = others.isEmpty ? [accent] : others
            theme.politicalClasses = theme.politicalClasses.indices.map { i in
                return mix(paper, palette[i % palette.count], shares[min(i / palette.count, 2)])
            }
        }
        let quiet = mix(ink, paper, 0.35).readable(on: [paper, land, water], ink: ink, ratio: 4.5)
        theme.legendPanel = ResolvedStyle(fill: paper, stroke: .none, strokeWidth: 0, opacity: 0.92, markerSize: 0)
        theme.legendText = ink
        theme.labels.input = ink
        theme.labels.subject = ink
        theme.labels.country = quiet
        theme.roles[.elevationPoints]?.fill = quiet
        theme.labels.peak = ink
        // Both measures start from a pale mixture, or low values would look like the land around them.
        let second = colors.palette.first { OKLab.hueDistance($0, accent) > 0.08 } ?? theme.data.bivariateCorners.a
        let both = mix(accent, second, 0.5)
        theme.data.bivariateCorners = (mix(paper, both, isDark ? 0.34 : 0.2), second, accent, mix(both, ink, 0.6))
        // A line is thin, so its lowest colour is stronger than that of an area.
        theme.refinedLineScale = [mix(paper, accent, 0.4), accent, mix(accent, ink, 0.55)]
        theme.data.missing = mix(paper, ink, isDark ? 0.32 : 0.24)
        let white = Paint.rgb(0xFF, 0xFF, 0xFF)
        theme.refinement = Refinement(insetMark: accent, onFocus: accent.contrast(with: white) >= 3 ? white : ink, quiet: quiet)
        return theme
    }
}

extension PlanarRect {
    /// The rectangle as a ring with rounded corners.
    func roundedRing(_ radius: Double) -> [PlanarPoint] {
        let r = min(radius, (x1 - x0) / 2, (y1 - y0) / 2)
        guard r > 0 else { return DataLegendBuilder.ring(self) }
        let steps = 6
        return [(x0 + r, y0 + r, 180.0), (x1 - r, y0 + r, 270), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90)].flatMap { x, y, start in
            (0...steps).map { i in
                let a = (start + 90 * Double(i) / Double(steps)) * .pi / 180
                return PlanarPoint(x: x + r * cos(a), y: y + r * sin(a))
            }
        }
    }
}
