// SPDX-License-Identifier: Apache-2.0
import CartographyProjection
import Foundation

/// Deterministic SVG for a resolved scene.
///
/// The adapter draws exactly what the scene holds: fills from clipped
/// polygons (even-odd never needed: rings keep their roles), strokes from
/// outlines projected as lines, point markers as circles, labels as text
/// with a halo (the family whose advances placed them, then generic
/// fallbacks; the renderer shapes the text). Numbers use fixed decimals;
/// element order is scene order. No embedded fonts, scripts or external
/// references. Gradients and patterns are the only elements with an id.
public struct SVGRenderer: Sendable {
    public var digits: Int
    /// Douglas–Peucker tolerance in output units for fills and outlines (level of detail);
    /// nil draws every projected vertex.
    public var simplification: Double?
    /// What the ids of gradients and patterns start with, so that several maps can share one HTML page.
    public var idPrefix: String

    /// A renderer with `digits` decimals and optional simplification.
    public init(digits: Int = 2, simplification: Double? = nil, idPrefix: String = "") {
        self.digits = digits
        self.simplification = simplification
        self.idPrefix = idPrefix
    }

    /// The SVG of a resolved map, titled by its preset and attributed to its catalog.
    public func render(_ map: ResolvedMap) -> String {
        render(map.scene, title: map.spec.preset.map { "\($0.id) v\($0.version)" }, attribution: map.catalogID)
    }

    /// The SVG of a scene with an optional title and attribution.
    public func render(_ scene: MapScene, title: String? = nil, attribution: String? = nil) -> String {
        let w = number(scene.frame.width), h = number(scene.frame.height), unit = scene.frame.unit.rawValue
        var out = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\(unit)\" height=\"\(h)\(unit)\" viewBox=\"0 0 \(w) \(h)\">\n"
        if let title { out += "<title>\(escape(title))</title>\n" }
        if let attribution { out += "<desc>\(escape(attribution)). Made with Natural Earth.</desc>\n" }
        var ids: [MapFill: String] = [:], defs = ""
        for item in scene.items where !item.area.polygons.isEmpty {
            guard let pattern = item.style.pattern, ids[pattern] == nil else { continue }
            let id = "\(idPrefix)fill\(ids.count + 1)"
            ids[pattern] = id
            defs += definition(pattern, id: id)
        }
        let corner = scene.cornerRadius > 0 ? "\(idPrefix)frame" : nil
        if let corner { defs = "<clipPath id=\"\(corner)\"><rect width=\"\(w)\" height=\"\(h)\" rx=\"\(number(scene.cornerRadius))\"/></clipPath>\n" + defs }
        if !defs.isEmpty { out += "<defs>\n\(defs)</defs>\n" }
        if let corner { out += "<g clip-path=\"url(#\(corner))\">\n" }
        var currentLayer: String?
        for item in scene.items {
            if item.layer != currentLayer {
                if currentLayer != nil { out += "</g>\n" }
                out += "<g data-layer=\"\(escape(item.layer))\">\n"
                currentLayer = item.layer
            }
            let feature = item.feature.map { " data-feature=\"\(escape($0.rawValue))\"" } ?? ""
            let focus = item.isFocus ? " data-focus=\"true\"" : ""
            let opacity = item.style.opacity < 1 ? " opacity=\"\(number(item.style.opacity))\"" : ""
            let area = simplification.map { item.area.simplified(tolerance: $0) } ?? item.area
            let outline = simplification.map { item.outline.simplified(tolerance: $0) } ?? item.outline
            if !area.polygons.isEmpty, item.style.fill != .none {
                let fill = item.style.pattern.flatMap { ids[$0] }.map { "url(#\($0))" } ?? item.style.fill.description
                out += "<path\(feature)\(focus) d=\"\(area.svgPathData(digits: digits))\" fill=\"\(fill)\" stroke=\"none\"\(opacity)/>\n"
            }
            if !outline.isEmpty, item.style.stroke != .none, item.style.strokeWidth > 0 {
                out += "<path\(feature)\(focus) d=\"\(outline.svgPathData(digits: digits))\" fill=\"none\" stroke=\"\(item.style.stroke)\" stroke-width=\"\(number(item.style.strokeWidth))\" stroke-linejoin=\"round\" stroke-linecap=\"round\"\(dash(item.style))\(opacity)/>\n"
            }
            for p in item.points {
                let stroke = item.style.stroke == .none || item.style.strokeWidth <= 0 ? "" :
                    " stroke=\"\(item.style.stroke)\" stroke-width=\"\(number(item.style.strokeWidth))\""
                out += "<circle\(feature)\(focus) cx=\"\(number(p.x))\" cy=\"\(number(p.y))\" r=\"\(number(item.style.markerSize))\" fill=\"\(item.style.fill)\"\(stroke)\(opacity)/>\n"
            }
        }
        if currentLayer != nil { out += "</g>\n" }
        if !scene.labels.isEmpty {
            let family = scene.labels[0].family
            out += "<g data-layer=\"labels\" font-family=\"'\(escape(family))', \(family == "Inter" ? "system-ui" : "'Noto Sans'"), sans-serif\" text-anchor=\"middle\" paint-order=\"stroke\" stroke-linejoin=\"round\">\n"
            for l in scene.labels {
                let feature = l.feature.map { " data-feature=\"\(escape($0.rawValue))\"" } ?? ""
                let lang = l.nameKey.hasPrefix("names.localized.") ? " xml:lang=\"\(escape(String(l.nameKey.dropFirst(16))))\"" : ""
                let dir = l.rightToLeft ? " direction=\"rtl\"" : ""
                let halo = l.halo == .none || l.haloWidth <= 0 ? "" : " stroke=\"\(l.halo)\" stroke-width=\"\(number(l.haloWidth))\""
                out += "<text\(feature) data-source-layer=\"\(escape(l.layer))\"\(lang)\(dir) x=\"\(number(l.x))\" y=\"\(number(l.y))\" font-size=\"\(number(l.size))\" font-weight=\"\(l.weight)\" fill=\"\(l.fill)\"\(halo)>\(escape(l.text))</text>\n"
            }
            out += "</g>\n"
        }
        if corner != nil { out += "</g>\n" }
        return out + "</svg>\n"
    }

    /// A gradient or pattern for `<defs>`.
    func definition(_ fill: MapFill, id: String) -> String {
        // Tiles are small, so their shapes need more digits than the map.
        func n(_ v: Double) -> String { SVGRenderer(digits: 4).number(v) }
        switch fill {
        case .gradient(let angle, let stops):
            let (a, b) = MapFill.ends(angle: angle)
            return "<linearGradient id=\"\(escape(id))\" x1=\"\(n(a.x))\" y1=\"\(n(a.y))\" x2=\"\(n(b.x))\" y2=\"\(n(b.y))\">"
                + stops.map { "<stop offset=\"\(n($0.offset))\" stop-color=\"\($0.paint)\"/>" }.joined() + "</linearGradient>\n"
        case .tile(let tile):
            let w = n(tile.width), h = n(tile.height)
            return "<pattern id=\"\(escape(id))\" patternUnits=\"userSpaceOnUse\" width=\"\(w)\" height=\"\(h)\"><rect width=\"\(w)\" height=\"\(h)\" fill=\"\(tile.background)\"/>"
                + tile.shapes.map { shape in
                    switch shape.outline {
                    case .rectangle(let x, let y, let width, let height):
                        "<rect x=\"\(n(x))\" y=\"\(n(y))\" width=\"\(n(width))\" height=\"\(n(height))\" fill=\"\(shape.paint)\"/>"
                    case .ellipse(let x, let y, let rx, let ry):
                        "<ellipse cx=\"\(n(x))\" cy=\"\(n(y))\" rx=\"\(n(rx))\" ry=\"\(n(ry))\" fill=\"\(shape.paint)\"/>"
                    case .polygon(let v):
                        "<polygon points=\"\(stride(from: 0, to: v.count - 1, by: 2).map { "\(n(v[$0])),\(n(v[$0 + 1]))" }.joined(separator: " "))\" fill-rule=\"evenodd\" fill=\"\(shape.paint)\"/>"
                    }
                }.joined() + "</pattern>\n"
        }
    }

    func dash(_ style: ResolvedStyle) -> String {
        style.dash.isEmpty ? "" : " stroke-dasharray=\"\(style.dash.map(number).joined(separator: " "))\""
    }

    /// Fixed decimals with trailing zeros removed, the same rule as path data.
    func number(_ v: Double) -> String {
        var t = String(format: "%.\(digits)f", v)
        if t.contains(".") {
            while t.hasSuffix("0") { t.removeLast() }
            if t.hasSuffix(".") { t.removeLast() }
        }
        return t == "-0" ? "0" : t
    }

    func escape(_ s: String) -> String {
        var out = ""
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(c)
            }
        }
        return out
    }
}
