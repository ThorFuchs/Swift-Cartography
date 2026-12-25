// SPDX-License-Identifier: Apache-2.0
import CartographyProjection
import Foundation

/// Lays out the key to a data layer from the top down, at the origin; the resolver moves it into its corner.
struct DataLegendBuilder {
    let theme: ThemeDefinition
    private var refined: Bool { theme.refinement != nil }
    private var textSize: Double { refined ? 11 : 9 }
    private var titleSize: Double { refined ? 11 : 10 }
    private var pad: Double { refined ? 10 : 6 }
    private var gap: Double { refined ? 8 : 6 }
    private var rowGap: Double { refined ? 5 : 4 }
    private var swatch: (width: Double, height: Double) { refined ? (14, 14) : (16, 10) }
    private var quiet: Paint { theme.refinement?.quiet ?? theme.legendText }
    private(set) var items: [SceneItem] = []
    private(set) var labels: [PlacedLabel] = []
    private var y = 0.0
    private var width = 0.0

    init(title: String?, unit: String?, theme: ThemeDefinition) {
        self.theme = theme
        if refined, let title, let unit {
            let m = measure(title, .semibold, titleSize), u = measure(unit, .regular, textSize)
            text(title, m, .semibold, titleSize, x: 0, top: 0)
            text(unit, u, .regular, textSize, x: m.width + 5, top: 0, fill: quiet)
            advance(m.width + 5 + u.width, m.ascent + m.descent + 3)
            return
        }
        let heading = switch (title, unit) {
        case (let t?, let u?): "\(t) (\(u))"
        case (let t?, nil): t
        case (nil, let u?): u
        case (nil, nil): ""
        }
        if !heading.isEmpty {
            let m = measure(heading, .semibold, titleSize)
            text(heading, m, .semibold, titleSize, x: 0, top: 0)
            advance(m.width, m.ascent + m.descent + 2)
        }
    }

    // MARK: Parts

    /// The colours of a scale: a strip with round ticks, or a swatch per class.
    mutating func scale(_ scale: BoundScale, count: Bool = false) {
        switch scale.mapping {
        case .continuous(let lo, let hi, _): strip(scale, lo, hi, integers: count)
        case .classes(let breaks) where breaks.isEmpty:
            // A field inside one class: nothing to compare, the colour alone.
            swatch(scale.colors[0], "All values")
        case .classes(let breaks):
            let t = breaks.map(NiceNumbers.text)
            for (i, color) in scale.colors.enumerated().reversed() {
                let label = i == 0 ? "< \(t[0])" : i == breaks.count ? "≥ \(t[i - 1])" : "\(t[i - 1]) – \(t[i])"
                swatch(color, label)
            }
        }
    }

    private mutating func strip(_ scale: BoundScale, _ lo: Double, _ hi: Double, integers: Bool) {
        let w = refined ? 160.0 : 150, h = refined ? 8.0 : 10, parts = 50
        var ticks: [(Double, String)] = []
        for count in [5, 4, 3, 2, 1] {
            var step = NiceNumbers.step(hi - lo, count: count)
            if integers { step = max(1, step) }
            let digits = NiceNumbers.decimals(step)
            ticks = NiceNumbers.multiples(of: step, lo, hi).map { ($0, String(format: "%.\(digits)f", $0)) }
            let needed = ticks.reduce(0) { $0 + measure($1.1, .regular, textSize).width + 6 }
            if ticks.count >= 2, needed <= w { break }
        }
        if ticks.count < 2 { ticks = [(lo, NiceNumbers.text(lo)), (hi, NiceNumbers.text(hi))] }
        // The outer labels may reach past the strip.
        let half = ticks.map { measure($0.1, .regular, textSize).width / 2 }
        func position(_ v: Double) -> Double { (v - lo) / (hi - lo) * w }
        let left = max(0, zip(ticks, half).map { $1 - position($0.0) }.max() ?? 0)
        let right = max(0, zip(ticks, half).map { position($0.0) + $1 - w }.max() ?? 0)
        if refined {
            // One rounded strip; the legend explains the scale, it is no mark of the data.
            let stops = (0...24).map { MapFill.Stop(offset: Double($0) / 24, paint: scale.color(lo + (hi - lo) * Double($0) / 24)) }
            var style = ResolvedStyle(fill: stops[12].paint, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0)
            style.pattern = .gradient(angle: 0, stops: stops)
            items.append(SceneItem(kind: .decoration, layer: Self.layer, feature: nil, isFocus: false,
                                   area: PlanarGeometry(polygons: [[rect(left, y, left + w, y + h).roundedRing(h / 2)]]), outline: PlanarGeometry(), points: [], style: style))
        }
        for i in 0..<(refined ? 0 : parts) {
            let a = Double(i) / Double(parts), b = Double(i + 1) / Double(parts)
            // Each part reaches under the next, so no gap shows between them.
            area(rect(left + a * w, y, left + min(w, b * w + (i < parts - 1 ? 0.5 : 0)), y + h), scale.color(lo + (hi - lo) * (a + b) / 2))
        }
        let top = y + h
        for (v, label) in ticks {
            let x = left + position(v)
            if !refined { line([PlanarPoint(x: x, y: top), PlanarPoint(x: x, y: top + 3)], theme.legendText, 0.6) }
            let m = measure(label, .regular, textSize)
            text(label, m, .regular, textSize, x: x - m.width / 2, top: top + 4, fill: quiet)
        }
        let m = measure("0", .regular, textSize)
        advance(left + w + right, h + 4 + m.ascent + m.descent)
    }

    mutating func swatch(_ color: Paint, _ label: String) {
        let m = measure(label, .regular, textSize), h = max(swatch.height, m.ascent + m.descent)
        area(rect(0, y + (h - swatch.height) / 2, swatch.width, y + (h + swatch.height) / 2), color, stroke: theme.legendPanel.stroke, radius: 4)
        text(label, m, .regular, textSize, x: swatch.width + gap, top: y + (h - m.ascent - m.descent) / 2)
        advance(swatch.width + gap + m.width, h)
    }

    /// The shares of a density: one field per level, labelled at both ends.
    mutating func levels(_ colors: [Paint], first: String, last: String) {
        let w = max(18, 90 / Double(colors.count)), h = refined ? 12.0 : 10
        for (i, c) in colors.enumerated() { area(rect(Double(i) * w, y, Double(i + 1) * w, y + h), c) }
        let a = measure(first, .regular, textSize), b = measure(last, .regular, textSize)
        let total = max(Double(colors.count) * w, a.width + b.width + 8)
        text(first, a, .regular, textSize, x: 0, top: y + h + 2)
        if colors.count > 1 { text(last, b, .regular, textSize, x: total - b.width, top: y + h + 2) }
        advance(total, h + 2 + a.ascent + a.descent)
    }

    /// A square of class colours: `a` rises to the right, `b` upwards.
    mutating func matrix(_ colors: [[Paint]], a: String, b: String) {
        let cell = refined ? 20.0 : 16, n = colors.count, side = Double(n) * cell
        let mb = measure("↑ \(b)", .regular, textSize), ma = measure("→ \(a)", .regular, textSize)
        text("↑ \(b)", mb, .regular, textSize, x: 0, top: y)
        let top = y + mb.ascent + mb.descent + 2
        for (j, row) in colors.enumerated() {
            for (i, c) in row.enumerated() {
                area(rect(Double(i) * cell, top + Double(n - 1 - j) * cell, Double(i + 1) * cell, top + Double(n - j) * cell), c, stroke: theme.data.edge)
            }
        }
        text("→ \(a)", ma, .regular, textSize, x: 0, top: top + side + 2)
        advance(max(side, ma.width, mb.width), top - y + side + 2 + ma.ascent + ma.descent)
    }

    /// Nested circles on a common base, each with its value.
    mutating func circles(_ entries: [(value: Double, radius: Double)], style: ResolvedStyle) {
        let largest = entries.map(\.radius).max() ?? 0, m = measure("0", .regular, textSize)
        let lineHeight = m.ascent + m.descent
        // Labels stand at the tops of the circles, but never closer than one line.
        var tops: [Double] = []
        for e in entries.sorted(by: { $0.radius > $1.radius }) {
            let wanted = 2 * largest - 2 * e.radius
            tops.append(max(wanted, (tops.last ?? -lineHeight) + lineHeight))
        }
        let height = max(2 * largest + lineHeight / 2, (tops.last ?? 0) + lineHeight), base = y + lineHeight / 2 + 2 * largest
        var widest = 0.0
        for (e, top) in zip(entries.sorted(by: { $0.radius > $1.radius }), tops) {
            var s = style
            s.markerSize = e.radius
            items.append(SceneItem(kind: .decoration, layer: Self.layer, feature: nil, isFocus: false, area: PlanarGeometry(), outline: PlanarGeometry(),
                                   points: [PlanarPoint(x: largest, y: base - e.radius)], style: s))
            let label = NiceNumbers.text(e.value), lm = measure(label, .regular, textSize), x = 2 * largest + 10
            line([PlanarPoint(x: largest, y: base - 2 * e.radius), PlanarPoint(x: x - 3, y: y + top + lineHeight / 2)], refined ? quiet : theme.legendText, 0.4)
            text(label, lm, .regular, textSize, x: x, top: y + top)
            widest = max(widest, x + lm.width)
        }
        advance(widest, max(height, base - y + 1))
    }

    /// Symbols of given sizes with their values, side by side.
    mutating func symbols(_ entries: [(value: Double, item: SceneItem, width: Double, height: Double)]) {
        let m = measure("0", .regular, textSize), h = entries.map(\.height).max() ?? 0
        var x = 0.0
        for e in entries {
            let label = NiceNumbers.text(e.value), lm = measure(label, .regular, textSize), w = max(e.width, lm.width)
            items.append(e.item.moved(dx: x + (w - e.width) / 2, dy: y + h, layer: Self.layer))
            text(label, lm, .regular, textSize, x: x + (w - lm.width) / 2, top: y + h + 3)
            x += w + 12
        }
        advance(x - 12, h + 3 + m.ascent + m.descent)
    }

    // MARK: Panel

    /// The finished legend in `corner`; throws when it does not fit the frame.
    func placed(in corner: InsetCorner, frame: MapFrame) throws(MapError) -> ([SceneItem], [PlacedLabel], PlanarRect) {
        let margin = refined ? 12.0 : 10, w = width + 2 * pad, h = y - rowGap + 2 * pad
        guard w <= frame.width / 2, h <= frame.height - 2 * margin else {
            throw .invalid("the data legend (\(Int(w.rounded(.up))) × \(Int(h.rounded(.up)))) does not fit the frame: at most half its width and its height less margins")
        }
        let x0 = corner == .topLeft || corner == .bottomLeft ? margin : frame.width - margin - w
        let y0 = corner == .topLeft || corner == .topRight ? margin : frame.height - margin - h
        let box = PlanarRect(x0: x0, y0: y0, x1: x0 + w, y1: y0 + h)
        let ring = refined ? box.roundedRing(10) : Self.ring(box)
        let panel = SceneItem(kind: .decoration, layer: Self.layer, feature: nil, isFocus: false, area: PlanarGeometry(polygons: [[ring]]),
                              outline: PlanarGeometry(lines: [ring + [ring[0]]]), points: [], style: theme.legendPanel)
        return ([panel] + items.map { $0.moved(dx: x0 + pad, dy: y0 + pad, layer: Self.layer) },
                labels.map { $0.moved(dx: x0 + pad, dy: y0 + pad) }, box)
    }

    // MARK: Primitives

    static let layer = "decoration:dataLegend"

    static func ring(_ r: PlanarRect) -> [PlanarPoint] {
        [PlanarPoint(x: r.x0, y: r.y0), PlanarPoint(x: r.x1, y: r.y0), PlanarPoint(x: r.x1, y: r.y1), PlanarPoint(x: r.x0, y: r.y1)]
    }

    private func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> PlanarRect { PlanarRect(x0: x0, y0: y0, x1: x1, y1: y1) }

    private func measure(_ s: String, _ face: LabelFontFace, _ size: Double) -> TextMeasure { TextMeasure.of(s, face: theme.face(face), size: size) }

    private mutating func advance(_ w: Double, _ h: Double) {
        width = max(width, w)
        y += h + rowGap
    }

    private mutating func area(_ r: PlanarRect, _ fill: Paint, stroke: Paint = .none, radius: Double = 0) {
        let ring = refined ? r.roundedRing(radius) : Self.ring(r)
        items.append(SceneItem(kind: .decoration, layer: Self.layer, feature: nil, isFocus: false, area: PlanarGeometry(polygons: [[ring]]),
                               outline: stroke == .none ? PlanarGeometry() : PlanarGeometry(lines: [ring + [ring[0]]]), points: [],
                               style: ResolvedStyle(fill: fill, stroke: stroke, strokeWidth: stroke == .none ? 0 : 0.5, opacity: 1, markerSize: 0)))
    }

    private mutating func line(_ points: [PlanarPoint], _ stroke: Paint, _ width: Double) {
        items.append(SceneItem(kind: .decoration, layer: Self.layer, feature: nil, isFocus: false, area: PlanarGeometry(), outline: PlanarGeometry(lines: [points]),
                               points: [], style: ResolvedStyle(fill: .none, stroke: stroke, strokeWidth: width, opacity: 1, markerSize: 0)))
    }

    private mutating func text(_ s: String, _ m: TextMeasure, _ face: LabelFontFace, _ size: Double, x: Double, top: Double, fill: Paint? = nil) {
        let face = theme.face(face)
        labels.append(PlacedLabel(layer: "dataLegend", feature: nil, text: s, nameKey: "legend", position: "legend", x: x + m.width / 2, y: top + m.ascent,
                                  box: rect(x, top, x + m.width, top + m.ascent + m.descent), family: face.family, weight: face.weight, size: size,
                                  fill: fill ?? theme.legendText, halo: .none, haloWidth: 0, rightToLeft: m.rightToLeft))
    }
}

extension SceneItem {
    func moved(dx: Double, dy: Double, layer: String) -> SceneItem {
        func m(_ p: PlanarPoint) -> PlanarPoint { PlanarPoint(x: p.x + dx, y: p.y + dy) }
        func g(_ g: PlanarGeometry) -> PlanarGeometry {
            PlanarGeometry(points: g.points.map(m), lines: g.lines.map { $0.map(m) }, polygons: g.polygons.map { $0.map { $0.map(m) } })
        }
        return SceneItem(kind: .decoration, layer: layer, feature: nil, isFocus: false, area: g(area), outline: g(outline), points: points.map(m), style: style)
    }
}

extension PlacedLabel {
    /// This label in one colour, without a halo.
    func painted(_ fill: Paint) -> PlacedLabel {
        PlacedLabel(layer: layer, feature: feature, text: text, nameKey: nameKey, position: position, x: x, y: y, box: box, family: family,
                    weight: weight, size: size, fill: fill, halo: .none, haloWidth: 0, rightToLeft: rightToLeft)
    }

    func moved(dx: Double, dy: Double) -> PlacedLabel {
        PlacedLabel(layer: layer, feature: feature, text: text, nameKey: nameKey, position: position, x: x + dx, y: y + dy,
                    box: PlanarRect(x0: box.x0 + dx, y0: box.y0 + dy, x1: box.x1 + dx, y1: box.y1 + dy), family: family, weight: weight,
                    size: size, fill: fill, halo: halo, haloWidth: haloWidth, rightToLeft: rightToLeft)
    }
}
