// SPDX-License-Identifier: Apache-2.0
#if canImport(CoreGraphics) && canImport(CoreText)
@testable import CartographyMap
import CartographyProjection
import CoreGraphics
import Foundation
@testable import MapDiagrams
import Testing

@Suite("Gradients and patterns in PDF")
struct PDFFillTests {
    static let red = Paint.rgb(255, 0, 0), green = Paint.rgb(0, 255, 0), blue = Paint.rgb(0, 0, 255), white = Paint.rgb(255, 255, 255)

    /// The left square has a tile whose upper left quarter is red, the right one a gradient from white down to blue.
    @Test func areasAreFilledAsInSVG() throws {
        func item(x: Double, _ fill: MapFill) -> SceneItem {
            let corners = [(x, 0.0), (x + 40, 0), (x + 40, 40), (x, 40)].map { PlanarPoint(x: $0.0, y: $0.1) }
            return SceneItem(kind: .area, layer: "a", feature: nil, isFocus: false, area: PlanarGeometry(polygons: [[corners]]),
                             outline: PlanarGeometry(), points: [],
                             style: ResolvedStyle(fill: Self.white, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0, pattern: fill))
        }
        let tile = MapFill.tile(MapTile(width: 20, height: 16, background: Self.green, shapes: [
            .init(.rectangle(x: 0, y: 0, width: 10, height: 8), paint: Self.red)]))
        let fade = MapFill.gradient(angle: 90, stops: [.init(offset: 0, paint: Self.white), .init(offset: 1, paint: Self.blue)])
        let scene = MapScene(frame: try MapFrame(width: 80, height: 44), items: [item(x: 0, tile), item(x: 40, fade)])
        let data = try #require(MapPDFRenderer.pdf(scene, title: nil, attribution: nil))
        let page = try #require(CGDataProvider(data: data as CFData).flatMap { CGPDFDocument($0)?.page(at: 1) })
        var bytes = [UInt8](repeating: 255, count: 80 * 44 * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: 80, height: 44, bitsPerComponent: 8, bytesPerRow: 320,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.drawPDFPage(page)
        }
        func isNear(_ x: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int) -> Bool {
            let at = (y * 80 + x) * 4
            return zip(0..<3, [r, g, b]).allSatisfy { abs(Int(bytes[at + $0]) - $1) <= 24 }
        }
        #expect(isNear(5, 4, 255, 0, 0) && isNear(15, 4, 0, 255, 0) && isNear(5, 12, 0, 255, 0))
        #expect(isNear(25, 20, 255, 0, 0) && isNear(5, 36, 255, 0, 0))
        #expect(isNear(60, 1, 255, 255, 255) && isNear(60, 20, 127, 127, 255) && isNear(60, 38, 0, 0, 255))
    }
}
#endif
