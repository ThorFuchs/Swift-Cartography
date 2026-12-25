// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreGraphics) && canImport(CoreText)
import CartographyMap
import CartographyProjection
import CoreGraphics
import CoreText
import Foundation

/// A tile that a pattern of a PDF keeps until its page is written.
private final class TileBox {
    let tile: MapTile
    init(_ tile: MapTile) { self.tile = tile }
}

/// One PDF page for a resolved scene, drawn like `SVGRenderer`: fills (non-zero), round-joined
/// strokes, circle markers, then labels centred on their anchor with a halo below the text.
/// Labels stay searchable text: Fira Sans where installed (the face that measured them), else
/// the system face of the same weight; CoreText shapes and falls back per script.
enum MapPDFRenderer {
    static func pdf(_ scene: MapScene, title: String?, attribution: String?) -> Data? {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: scene.frame.width, height: scene.frame.height)
        var info: [CFString: Any] = [kCGPDFContextCreator: "Swift-Cartography"]
        if let title { info[kCGPDFContextTitle] = title }
        if let attribution { info[kCGPDFContextSubject] = "\(attribution). Made with Natural Earth." }
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { return nil }
        context.beginPDFPage(nil)
        // Scene coordinates grow downwards.
        context.translateBy(x: 0, y: scene.frame.height)
        context.scaleBy(x: 1, y: -1)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        if scene.cornerRadius > 0 {
            context.addPath(CGPath(roundedRect: box, cornerWidth: scene.cornerRadius, cornerHeight: scene.cornerRadius, transform: nil))
            context.clip()
        }
        for item in scene.items {
            context.saveGState()
            context.setAlpha(item.style.opacity)
            if !item.area.polygons.isEmpty, let fill = color(item.style.fill) {
                context.beginPath()
                for polygon in item.area.polygons { for ring in polygon { addRing(ring, to: context) } }
                switch item.style.pattern {
                case .gradient(let angle, let stops)?:
                    // Across the box of the area, as `objectBoundingBox` in SVG.
                    let box = context.boundingBoxOfPath, (a, b) = MapFill.ends(angle: angle)
                    context.clip(using: .winding)
                    if let space = CGColorSpace(name: CGColorSpace.sRGB),
                       let gradient = CGGradient(colorsSpace: space, colors: stops.compactMap { color($0.paint) } as CFArray, locations: stops.map { CGFloat($0.offset) }) {
                        context.translateBy(x: box.minX, y: box.minY)
                        context.scaleBy(x: box.width, y: box.height)
                        context.drawLinearGradient(gradient, start: CGPoint(x: a.x, y: a.y), end: CGPoint(x: b.x, y: b.y),
                                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    }
                    context.restoreGState()
                    context.saveGState()
                    context.setAlpha(item.style.opacity)
                case .tile(let tile)?:
                    if let space = CGColorSpace(patternBaseSpace: nil), let pattern = tilePattern(tile, height: scene.frame.height) {
                        var alpha: CGFloat = 1
                        context.setFillColorSpace(space)
                        context.setFillPattern(pattern, colorComponents: &alpha)
                    } else {
                        context.setFillColor(fill)
                    }
                    context.fillPath(using: .winding)
                case nil:
                    context.setFillColor(fill)
                    context.fillPath(using: .winding)
                }
            }
            if !item.outline.isEmpty, let stroke = color(item.style.stroke), item.style.strokeWidth > 0 {
                context.beginPath()
                for line in item.outline.lines { addLine(line, to: context) }
                for polygon in item.outline.polygons { for ring in polygon { addRing(ring, to: context) } }
                context.setStrokeColor(stroke)
                context.setLineWidth(item.style.strokeWidth)
                context.setLineDash(phase: 0, lengths: item.style.dash.map { CGFloat($0) })
                context.strokePath()
                context.setLineDash(phase: 0, lengths: [])
            }
            for p in item.points {
                let r = item.style.markerSize
                let circle = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
                if let fill = color(item.style.fill) {
                    context.setFillColor(fill)
                    context.fillEllipse(in: circle)
                }
                if let stroke = color(item.style.stroke), item.style.strokeWidth > 0 {
                    context.setStrokeColor(stroke)
                    context.setLineWidth(item.style.strokeWidth)
                    context.strokeEllipse(in: circle)
                }
            }
            context.restoreGState()
        }
        for label in scene.labels { draw(label, in: context) }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    /// The tile as a vector pattern of the page, whose coordinates grow upwards.
    static func tilePattern(_ tile: MapTile, height: Double) -> CGPattern? {
        var callbacks = CGPatternCallbacks(version: 0, drawPattern: { info, context in
            guard let info else { return }
            MapPDFRenderer.draw(Unmanaged<TileBox>.fromOpaque(info).takeUnretainedValue().tile, in: context)
        }, releaseInfo: { info in
            guard let info else { return }
            Unmanaged<TileBox>.fromOpaque(info).release()
        })
        let bounds = CGRect(x: 0, y: 0, width: tile.width, height: tile.height)
        return CGPattern(info: Unmanaged.passRetained(TileBox(tile)).toOpaque(), bounds: bounds,
                         matrix: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height),
                         xStep: tile.width, yStep: tile.height, tiling: .constantSpacing, isColored: true, callbacks: &callbacks)
    }

    static func draw(_ tile: MapTile, in context: CGContext) {
        if let ground = color(tile.background) {
            context.setFillColor(ground)
            context.fill(CGRect(x: 0, y: 0, width: tile.width, height: tile.height))
        }
        for shape in tile.shapes {
            guard let paint = color(shape.paint) else { continue }
            context.setFillColor(paint)
            switch shape.outline {
            case .rectangle(let x, let y, let width, let height):
                context.fill(CGRect(x: x, y: y, width: width, height: height))
            case .ellipse(let x, let y, let rx, let ry):
                context.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
            case .polygon(let v):
                context.beginPath()
                context.addLines(between: stride(from: 0, to: v.count - 1, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) })
                context.closePath()
                context.fillPath(using: .evenOdd)
            }
        }
    }

    static func addRing(_ ring: [PlanarPoint], to context: CGContext) {
        guard let first = ring.first else { return }
        context.move(to: CGPoint(x: first.x, y: first.y))
        for p in ring.dropFirst() { context.addLine(to: CGPoint(x: p.x, y: p.y)) }
        context.closePath()
    }

    static func addLine(_ line: [PlanarPoint], to context: CGContext) {
        guard let first = line.first else { return }
        context.move(to: CGPoint(x: first.x, y: first.y))
        for p in line.dropFirst() { context.addLine(to: CGPoint(x: p.x, y: p.y)) }
    }

    static func color(_ paint: Paint) -> CGColor? {
        guard case .rgb(let r, let g, let b) = paint else { return nil }
        return CGColor(srgbRed: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, alpha: 1)
    }

    static func font(family: String, weight: Int, size: Double) -> CTFont {
        let postScript = family.replacingOccurrences(of: " ", with: "") + (weight >= 600 ? "-SemiBold" : "-Regular")
        let named = CTFontCreateWithName(postScript as CFString, size, nil)
        if (CTFontCopyPostScriptName(named) as String) == postScript { return named }
        let traits: [CFString: Any] = [kCTFontWeightTrait: weight >= 600 ? 0.3 : 0.0]
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontTraitsAttribute: traits] as CFDictionary)
        let system = CTFontCreateUIFontForLanguage(.system, size, nil) ?? named
        return CTFontCreateCopyWithAttributes(system, size, nil, descriptor)
    }

    static func draw(_ label: PlacedLabel, in context: CGContext) {
        let font = font(family: label.family, weight: label.weight, size: label.size)
        func line(_ attributes: [NSAttributedString.Key: Any]) -> CTLine {
            var all = attributes
            all[NSAttributedString.Key(kCTFontAttributeName as String)] = font
            return CTLineCreateWithAttributedString(NSAttributedString(string: label.text, attributes: all))
        }
        let plain = line([:])
        let width = CTLineGetTypographicBounds(plain, nil, nil, nil)
        context.saveGState()
        // Text space is y-up: flip back around the baseline.
        context.textMatrix = .identity
        context.translateBy(x: label.x - width / 2, y: label.y)
        context.scaleBy(x: 1, y: -1)
        if let halo = color(label.halo), label.haloWidth > 0 {
            context.setTextDrawingMode(.stroke)
            context.setLineWidth(label.haloWidth)
            context.setStrokeColor(halo)
            context.textPosition = .zero
            CTLineDraw(line([NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]), context)
        }
        context.setTextDrawingMode(.fill)
        if let fill = color(label.fill) { context.setFillColor(fill) }
        context.textPosition = .zero
        CTLineDraw(line([NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]), context)
        context.restoreGState()
    }
}
#endif
