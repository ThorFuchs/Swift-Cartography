// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import CartographyCore
import CartographyIO
@testable import CartographyProjection

/// Differential test against the pinned d3-geo reference (Tools/D3Reference).
/// Same spherical convention on both sides: great-circle edges, D3 winding.
@Suite("D3-Geo differential (SC02)")
struct D3DifferentialTests {
    struct Case: @unchecked Sendable, CustomTestStringConvertible {
        let raw: [String: Any]
        var testDescription: String {
            var parts = ["\(raw["geometry"]!)", "\(raw["profile"]!)"]
            for key in ["parallels", "clipAngle", "rotate", "center", "clipExtent", "fitExtent", "precision"] where raw[key] != nil {
                parts.append("\(key)=\(raw[key]!)")
            }
            return parts.joined(separator: " ")
        }
    }

    nonisolated(unsafe) static let reference: [String: Any] = {
        let url = Bundle.module.url(forResource: "Fixtures/d3-reference", withExtension: "json")!
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    }()

    static let cases: [Case] = (reference["cases"] as! [[String: Any]]).map(Case.init)

    static func geometry(_ name: String) throws -> ProjectableGeometry {
        if name == "sphere" { return .sphere }
        if name.hasPrefix("ne:") {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("CartographyIOTests/Fixtures/ne_50m_admin_0_\(name.dropFirst(3)).geojson")
            let doc = try GeoJSONDecoder().decode(Array(try Data(contentsOf: url)))
            guard case .feature(let f) = doc.content, let g = f.geometry else { throw CocoaError(.fileReadCorruptFile) }
            return ProjectableGeometry(g, linearEdges: .asGreatCircle)
        }
        let all = reference["geometry"] as! [String: Any]
        let json = try JSONSerialization.data(withJSONObject: all[name]!)
        var decoder = GeoJSONDecoder()
        decoder.edges = .greatCircle
        decoder.winding = .interiorRight
        guard case .geometry(let g) = try decoder.decode(Array(json)).content else { throw CocoaError(.fileReadCorruptFile) }
        return ProjectableGeometry(g)
    }

    static func projection(_ c: [String: Any], _ geometry: ProjectableGeometry) -> Projection? {
        var p = Projection(Projection.Profile(rawValue: c["profile"] as! String)!)
        if let v = c["parallels"] as? [Double] { p = Projection.conicEqualArea(parallels: (v[0], v[1])) }
        if let a = c["clipAngle"] as? Double { p = p.clipped(.circle(degrees: a)) }
        if let r = c["rotate"] as? [Double] { p = p.rotated(r[0], r[1], r.count > 2 ? r[2] : 0) }
        if let v = c["center"] as? [Double] { p = p.centered(longitude: v[0], latitude: v[1]) }
        if let s = c["scale"] as? Double { p = p.scaled(s) }
        if let t = c["translate"] as? [Double] { p = p.translated(x: t[0], y: t[1]) }
        if let precision = c["precision"] as? Double { p = p.withPrecision(precision) }
        if let e = c["clipExtent"] as? [[Double]] { p = p.clipped(to: PlanarRect(x0: e[0][0], y0: e[0][1], x1: e[1][0], y1: e[1][1])) }
        if let e = c["fitExtent"] as? [[Double]] {
            guard let fitted = p.fitted(to: PlanarRect(x0: e[0][0], y0: e[0][1], x1: e[1][0], y1: e[1][1]), geometry) else { return nil }
            p = fitted
        }
        return p
    }

    final class Recorder: GeoStreamSink {
        var events: [Any] = []
        func point(_ x: Double, _ y: Double, _ mark: Int) { events.append([x, y]) }
        func lineStart() { events.append("ls") }
        func lineEnd() { events.append("le") }
        func polygonStart() { events.append("ps") }
        func polygonEnd() { events.append("pe") }
        func sphere() { events.append("sphere") }
    }

    @Test(arguments: cases)
    func matchesD3(_ c: Case) throws {
        let geometry = try Self.geometry(c.raw["geometry"] as! String)
        let projection = try #require(Self.projection(c.raw, geometry))
        let scale = c.raw["scaleOut"] as! Double, translate = c.raw["translateOut"] as! [Double]
        #expect(abs(projection.scale - scale) <= 1e-9 * scale)
        #expect(abs(projection.translate.x - translate[0]) < 1e-7 && abs(projection.translate.y - translate[1]) < 1e-7)

        let recorder = Recorder()
        geometry.stream(into: projection.stream(into: recorder))
        let expected = c.raw["events"] as! [Any]
        #expect(recorder.events.count == expected.count, "event count")
        var worst = 0.0
        for (i, (mine, theirs)) in zip(recorder.events, expected).enumerated() {
            switch (mine, theirs) {
            case (let a as String, let b as String):
                if a != b { Issue.record("event \(i): \(a) vs \(b)"); return }
            case (let a as [Double], let b as [Any]):
                let bx = (b[0] as! NSNumber).doubleValue, by = (b[1] as! NSNumber).doubleValue
                worst = max(worst, abs(a[0] - bx), abs(a[1] - by))
                if abs(a[0] - bx) > 1e-6 || abs(a[1] - by) > 1e-6 {
                    Issue.record("event \(i): (\(a[0]), \(a[1])) vs (\(bx), \(by))"); return
                }
            default:
                Issue.record("event \(i): \(mine) vs \(theirs)"); return
            }
        }
        #expect(worst <= 1e-6)
    }
}

