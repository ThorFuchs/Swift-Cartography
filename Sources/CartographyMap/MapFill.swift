// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A gradient or a pattern in place of the one colour of an area.
///
/// It is for areas that stand for a category, such as the classes of a political map. An area whose colour
/// stands for a number has none, because another shade would be another value.
public enum MapFill: Sendable, Hashable {
    /// A straight gradient across the box of each area. `angle` in degrees: 0 from left to right, 90 from top to bottom.
    case gradient(angle: Double, stops: [Stop])
    /// A tile repeated from the corner of the frame, so that neighbouring areas continue it.
    case tile(MapTile)

    /// A colour of a gradient at `offset`, from 0 to 1.
    public struct Stop: Sendable, Hashable {
        public let offset: Double
        public let paint: Paint

        /// A stop; the offsets of a gradient rise.
        public init(offset: Double, paint: Paint) {
            self.offset = offset
            self.paint = paint
        }
    }

    /// Whether it can be drawn; an area with another one keeps its colour.
    var isDrawable: Bool {
        switch self {
        case .gradient(let angle, let stops):
            angle.isFinite && stops.count >= 2 && stops.allSatisfy { (0...1).contains($0.offset) && $0.paint != .none }
                && zip(stops, stops.dropFirst()).allSatisfy { $0.offset <= $1.offset }
        case .tile(let tile):
            (1...1000).contains(tile.width) && (1...1000).contains(tile.height) && tile.background != .none
        }
    }

    /// Both ends of a gradient in a box of 1 × 1, from edge to edge at every angle.
    package static func ends(angle: Double) -> (start: (x: Double, y: Double), end: (x: Double, y: Double)) {
        let x = cos(angle * .pi / 180), y = sin(angle * .pi / 180), reach = 0.5 / max(abs(x), abs(y))
        return ((0.5 - x * reach, 0.5 - y * reach), (0.5 + x * reach, 0.5 + y * reach))
    }
}

/// The cell of a pattern: shapes on a ground, in frame units, y down.
///
/// A shape that crosses an edge has to come again at the opposite one, because each cell is clipped.
public struct MapTile: Sendable, Hashable {
    /// One shape in one colour.
    public struct Shape: Sendable, Hashable {
        /// The form of a shape, in the coordinates of its tile.
        public enum Outline: Sendable, Hashable {
            case rectangle(x: Double, y: Double, width: Double, height: Double)
            case ellipse(centerX: Double, centerY: Double, radiusX: Double, radiusY: Double)
            /// Corners as x, y, x, y, …; inside by the even-odd rule.
            case polygon([Double])
        }
        public let outline: Outline
        public let paint: Paint

        /// A shape of a tile.
        public init(_ outline: Outline, paint: Paint) {
            self.outline = outline
            self.paint = paint
        }
    }

    public let width: Double
    public let height: Double
    public let background: Paint
    public let shapes: [Shape]

    /// A tile of `width` × `height`, at least 1 and at most 1000 each.
    public init(width: Double, height: Double, background: Paint, shapes: [Shape]) {
        self.width = width
        self.height = height
        self.background = background
        self.shapes = shapes
    }
}
