// SPDX-License-Identifier: Apache-2.0

/// Advance widths of one pinned font face (generated table, see `Tools/LabelMetrics`).
public struct LabelFontFace: Sendable {
    public let id: String
    public let family: String
    public let weight: Int
    public let sha256: String
    public let unitsPerEm: Int
    public let ascender: Int
    public let descender: Int
    /// Calibrated em per character for scripts outside the table, in `LabelScript` order.
    let scriptEm: [Double]
    let ranges: [LabelAdvanceRange]

    /// The advance of one scalar in em, and whether it was measured (table) or estimated (script average).
    func advance(_ scalar: Unicode.Scalar) -> (em: Double, measured: Bool) {
        let v = scalar.value
        for range in ranges where v >= range.first && v < range.first + UInt32(range.advances.count) {
            let a = range.advances[Int(v - range.first)]
            if a > 0 { return (Double(a) / Double(unitsPerEm), true) }
        }
        return (scriptEm[LabelScript(v).rawValue], false)
    }
}

struct LabelAdvanceRange: Sendable {
    let first: UInt32
    let advances: [UInt16]
}

/// Coarse script classes for width estimates and direction (keep in sync with label_metrics.py).
enum LabelScript: Int, Sendable {
    case arabic, hebrew, devanagari, bengali, han, kana, hangul, other

    init(_ cp: UInt32) {
        switch cp {
        case 0x0590...0x05FF, 0xFB1D...0xFB4F: self = .hebrew
        case 0x0600...0x06FF, 0x0750...0x077F, 0x08A0...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: self = .arabic
        case 0x0900...0x097F: self = .devanagari
        case 0x0980...0x09FF: self = .bengali
        case 0x3040...0x30FF, 0x31F0...0x31FF: self = .kana
        case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: self = .hangul
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x3000...0x303F, 0xF900...0xFAFF, 0xFF00...0xFFEF: self = .han
        default: self = .other
        }
    }
}

/// The measured extent of a label string in one face and size.
public struct TextMeasure: Sendable, Equatable {
    public let width: Double
    public let ascent: Double
    public let descent: Double
    /// Scalars measured from the advance table vs estimated from a script average.
    public let measuredScalars: Int
    public let estimatedScalars: Int
    /// The first strong character is Hebrew or Arabic (the renderer applies bidi and shaping).
    public let rightToLeft: Bool

    /// Measures `text` in `face` at `size` points from the pinned advance table.
    public static func of(_ text: String, face: LabelFontFace, size: Double) -> TextMeasure {
        var em = 0.0, measured = 0, estimated = 0
        var rtl: Bool?
        for s in text.unicodeScalars {
            let (a, m) = face.advance(s)
            em += a
            if m { measured += 1 } else { estimated += 1 }
            if rtl == nil, s.properties.isAlphabetic {
                let script = LabelScript(s.value)
                rtl = script == .arabic || script == .hebrew
            }
        }
        let upem = Double(face.unitsPerEm)
        return TextMeasure(width: em * size, ascent: Double(face.ascender) / upem * size,
                           descent: Double(face.descender) / upem * size,
                           measuredScalars: measured, estimatedScalars: estimated, rightToLeft: rtl ?? false)
    }
}
