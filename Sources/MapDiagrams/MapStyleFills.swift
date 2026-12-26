// SPDX-License-Identifier: Apache-2.0
import CartographyMap
import ColorKit
import DiagramKit
import Paint

extension MapDiagramEngine {
    /// The gradients and patterns of a document style, at the place of their palette colour. A pattern that the
    /// tile catalogue does not have is nil, so its area keeps the plain colour.
    nonisolated static func fills(of style: DiagramStyle) -> [MapFill?] {
        func rgb(_ c: DiagramColor) -> RGBColor { RGBColor(red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255) }
        let page = style.background.map(rgb) ?? RGBColor(red: 1, green: 1, blue: 1)
        return zip(style.palette, style.fills).map { color, fill in
            switch fill {
            case .plain: nil
            case .gradient(let gradient):
                .gradient(angle: gradient.angle, stops: gradient.stops.map { .init(offset: $0.offset, paint: .rgb($0.color.red, $0.color.green, $0.color.blue)) })
            case .pattern(let pattern):
                (try? TileCatalog.bundled().pattern(pattern.name)).flatMap { tile in
                    MapTile(tile, TileFill(tile, color: rgb(color), page: page, ground: pattern.background.map(rgb), cellWidth: pattern.size))
                }.map(MapFill.tile)
            }
        }
    }
}

extension MapTile {
    /// One cell of `pattern` in the colours and the size of `fill`.
    init?(_ pattern: TilePattern, _ fill: TileFill) {
        func paint(_ channel: TileChannel) -> CartographyMap.Paint? {
            guard let hex = try? fill.colors[channel]?.hex(), let color = RGBColor(hex: hex) else { return nil }
            func byte(_ value: Double) -> UInt8 { UInt8((min(1, max(0, value)) * 255).rounded()) }
            return .rgb(byte(color.red), byte(color.green), byte(color.blue))
        }
        guard let ground = paint(.background) else { return nil }
        self.init(width: fill.cellWidth, height: fill.cellHeight, background: ground,
                  shapes: pattern.shapes(width: fill.cellWidth, height: fill.cellHeight).compactMap { shape in
                      guard let color = paint(shape.channel) else { return nil }
                      let outline: Shape.Outline = switch shape.outline {
                      case .rectangle(let x, let y, let width, let height): .rectangle(x: x, y: y, width: width, height: height)
                      case .ellipse(let x, let y, let rx, let ry): .ellipse(centerX: x, centerY: y, radiusX: rx, radiusY: ry)
                      case .polygon(let points): .polygon(points)
                      }
                      return Shape(outline, paint: color)
                  })
    }
}
