// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Round numbers for scales and legends.
enum NiceNumbers {
    /// The largest of 1, 2, 5 × 10ⁿ that is at most `v` (v > 0).
    static func floor(_ v: Double) -> Double {
        let magnitude = pow(10, Foundation.floor(log10(v)))
        let f = v / magnitude
        return (f >= 5 - 1e-9 ? 5 : f >= 2 - 1e-9 ? 2 : 1) * magnitude
    }

    /// A step of 1, 2 or 5 × 10ⁿ that splits `span` into about `count` parts.
    static func step(_ span: Double, count: Int) -> Double {
        let raw = span / Double(count)
        let magnitude = pow(10, Foundation.floor(log10(raw)))
        let f = raw / magnitude
        return (f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10) * magnitude
    }

    /// Multiples of `step` inside [lo, hi], computed without accumulating error.
    static func multiples(of step: Double, _ lo: Double, _ hi: Double) -> [Double] {
        let first = (lo / step - 1e-9).rounded(.up), last = (hi / step + 1e-9).rounded(.down)
        guard first <= last, last - first < 1000 else { return [] }
        return stride(from: first, through: last, by: 1).map { clean($0 * step, step: step) }
    }

    /// `v` rounded to the decimals of `step`, so that 3 × 0.1 is 0.3.
    static func clean(_ v: Double, step: Double) -> Double {
        let r = Double(String(format: "%.\(decimals(step))f", v)) ?? v
        return r == 0 ? 0 : r
    }

    static func decimals(_ step: Double) -> Int { min(15, max(0, Int(-Foundation.floor(log10(step) + 1e-9)))) }

    /// The shortest text that reads back as `v`, without an exponent for common sizes.
    static func text(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }
        return "\(v)"
    }
}

/// Interpolation in OKLab (Ottosson 2020): steps of equal size look equally large.
enum OKLab {
    static func from(_ paint: Paint) -> SIMD3<Double> {
        guard case .rgb(let r, let g, let b) = paint else { return .zero }
        func linear(_ v: UInt8) -> Double {
            let c = Double(v) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let R = linear(r), G = linear(g), B = linear(b)
        let l = cbrt(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B)
        let m = cbrt(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B)
        let s = cbrt(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B)
        return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
    }

    static func paint(_ v: SIMD3<Double>) -> Paint {
        func cube(_ x: Double) -> Double { x * x * x }
        let l = cube(v.x + 0.3963377774 * v.y + 0.2158037573 * v.z)
        let m = cube(v.x - 0.1055613458 * v.y - 0.0638541728 * v.z)
        let s = cube(v.x - 0.0894841775 * v.y - 1.2914855480 * v.z)
        func byte(_ c: Double) -> UInt8 {
            let e = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
            return UInt8((min(1, max(0, e)) * 255).rounded())
        }
        return .rgb(byte(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                    byte(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                    byte(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }

    /// How far two colours are apart in hue and saturation.
    static func hueDistance(_ a: Paint, _ b: Paint) -> Double {
        let d = from(a) - from(b)
        return (d.y * d.y + d.z * d.z).squareRoot()
    }

    static func mix(_ a: Paint, _ b: Paint, _ t: Double) -> Paint {
        if t <= 0 { return a }
        if t >= 1 { return b }
        let p = from(a), q = from(b)
        return paint(p + (q - p) * t)
    }

    /// The colour at `t` in [0, 1] along evenly spaced stops.
    static func sample(_ stops: [Paint], _ t: Double) -> Paint {
        let x = min(1, max(0, t)) * Double(stops.count - 1)
        let i = min(Int(x), stops.count - 2)
        return mix(stops[i], stops[i + 1], x - Double(i))
    }
}

/// The colours of data marks and scales that a map does not set itself.
struct DataPalette: Sendable {
    private static func rgb(_ hex: UInt32) -> Paint { .rgb(UInt8(hex >> 16), UInt8((hex >> 8) & 0xFF), UInt8(hex & 0xFF)) }

    /// Light sand to dark aubergine: distinct from the themes' blue water at every step.
    var sequential = [rgb(0xFBE3B8), rgb(0xF4B77A), rgb(0xE0805A), rgb(0xB64B5A), rgb(0x7A2A5C), rgb(0x3E1547)]
    /// Blue through near-white to red-brown.
    var diverging = [rgb(0x1F4E79), rgb(0x7FA6C9), rgb(0xF3EFE8), rgb(0xDC9272), rgb(0x96371F)]
    /// Fixed order for named items; eight without a style.
    var categorical = [rgb(0x1F5F8B), rgb(0xC1502E), rgb(0x3A7D44), rgb(0x7B4B94), rgb(0xB0801A), rgb(0x2A8C8C), rgb(0xB03A68), rgb(0x5C5C5C)]
    var accent = rgb(0xB23A48)
    var ink = rgb(0x2B2B2B)
    /// Edges between marks and the halo of names.
    var edge = rgb(0xFFFFFF)
    var missing = ColorScale.defaultMissing
    /// The corners of ``bivariate(_:)``.
    var bivariateCorners = (low: rgb(0xE9E6E1), a: rgb(0xD0603F), b: rgb(0x3D86AE), both: rgb(0x46244F))

    /// `classes` × `classes` colours, `[b][a]`: a towards red, b towards blue, both towards dark violet
    /// (without a style).
    func bivariate(_ classes: Int) -> [[Paint]] {
        let (low, highA, highB, both) = bivariateCorners
        let n = Double(classes - 1)
        return (0..<classes).map { b in
            (0..<classes).map { a in OKLab.mix(OKLab.mix(low, highA, Double(a) / n), OKLab.mix(highB, both, Double(a) / n), Double(b) / n) }
        }
    }
}

/// A colour scale bound to its data: every domain is known.
struct BoundScale: Sendable {
    enum Mapping: Sendable {
        case continuous(lo: Double, hi: Double, mid: Double?)
        case classes([Double])
    }
    let mapping: Mapping
    /// Continuous: evenly spaced stops. Classes: one colour per class.
    let colors: [Paint]
    let missing: Paint

    /// Binds `scale` to `values`; throws when a value lies outside a declared domain.
    /// `includesZero` starts an automatic sequential domain at zero (counts).
    init(_ scale: ColorScale, values: [Double], includesZero: Bool = false, palette: DataPalette = DataPalette()) throws(MapError) {
        missing = scale.missing == ColorScale.defaultMissing ? palette.missing : scale.missing
        let least = values.min() ?? 0, most = values.max() ?? 1
        func inside(_ d: ClosedRange<Double>) throws(MapError) {
            for v in values where !d.contains(v) {
                throw .invalid("data: value \(NiceNumbers.text(v)) is outside the domain \(NiceNumbers.text(d.lowerBound))...\(NiceNumbers.text(d.upperBound))")
            }
        }
        func widened(_ a: Double, _ b: Double) -> (Double, Double) {
            var lo = a, hi = b
            if lo == hi { if lo == 0 { hi = 1 } else { lo = min(0, lo); hi = max(0, hi) } }
            let step = NiceNumbers.step(hi - lo, count: 5)
            return (NiceNumbers.clean((lo / step + 1e-9).rounded(.down) * step, step: step), NiceNumbers.clean((hi / step - 1e-9).rounded(.up) * step, step: step))
        }
        switch scale.kind {
        case .sequential(let domain):
            if let domain { try inside(domain) }
            let (lo, hi) = domain.map { ($0.lowerBound, $0.upperBound) } ?? widened(includesZero ? min(0, least) : least, most)
            mapping = .continuous(lo: lo, hi: hi, mid: nil)
            colors = scale.colors.isEmpty ? palette.sequential : scale.colors
        case .diverging(let mid, let domain):
            if let domain { try inside(domain) }
            if let domain {
                mapping = .continuous(lo: domain.lowerBound, hi: domain.upperBound, mid: mid)
            } else {
                let reach = max(abs(least - mid), abs(most - mid))
                let (_, r) = widened(0, reach == 0 ? 1 : reach)
                mapping = .continuous(lo: mid - r, hi: mid + r, mid: mid)
            }
            colors = scale.colors.isEmpty ? palette.diverging : scale.colors
        case .classes(let breaks):
            mapping = .classes(breaks)
            let n = breaks.count
            colors = scale.colors.isEmpty ? (0...n).map { OKLab.sample(palette.sequential, Double($0) / Double(n)) } : scale.colors
        }
    }

    func color(_ v: Double) -> Paint {
        switch mapping {
        case .classes(let breaks):
            return colors[breaks.count { $0 <= v }]
        case .continuous(let lo, let hi, nil):
            return OKLab.sample(colors, (v - lo) / (hi - lo))
        case .continuous(let lo, let hi, let mid?):
            // Each side fills its own half, so the midpoint always has the middle colour.
            return OKLab.sample(colors, v < mid ? 0.5 * (v - lo) / (mid - lo) : 0.5 + 0.5 * (v - mid) / (hi - mid))
        }
    }

    /// The same scale in classes, for filled contours: round breaks inside the domain, each
    /// class in the colour of its middle. Classes without any of `values` at the ends are left out.
    func banded(_ values: [Double]) -> BoundScale {
        guard case .continuous(let lo, let hi, _) = mapping else { return self }
        var breaks: [Double] = []
        for count in [8, 10, 5, 4, 20] where breaks.isEmpty {
            let step = NiceNumbers.step(hi - lo, count: count)
            breaks = NiceNumbers.multiples(of: step, lo, hi).filter { $0 > lo && $0 < hi }
        }
        if breaks.isEmpty { breaks = [(lo + hi) / 2] }
        let edges = [lo] + breaks + [hi], all = zip(edges, edges.dropFirst()).map { color(($0 + $1) / 2) }
        let first = breaks.count { $0 <= values.min() ?? lo }, last = breaks.count { $0 <= values.max() ?? hi }
        return BoundScale(mapping: .classes(Array(breaks[first..<last])), colors: Array(all[first...last]), missing: missing)
    }

    private init(mapping: Mapping, colors: [Paint], missing: Paint) {
        self.mapping = mapping
        self.colors = colors
        self.missing = missing
    }
}
