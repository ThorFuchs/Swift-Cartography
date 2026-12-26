// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyNaturalEarth
import CartographyProjection
import Foundation

// MARK: Public results

/// One placed label, ready to draw. `x`/`y` is the text anchor: horizontal centre on the baseline.
public struct PlacedLabel: Sendable, Equatable {
    public let layer: String
    public let feature: FeatureID?
    public let text: String
    /// Where the text came from: `override`, `input`, `names.label` or `names.localized.<tag>`.
    public let nameKey: String
    /// `center` for area labels; `E`, `W`, `NE`, `SE`, `NW`, `SW`, `N`, `S` around a point.
    public let position: String
    public let x: Double
    public let y: Double
    public let box: PlanarRect
    public let family: String
    public let weight: Int
    public let size: Double
    public let fill: Paint
    public let halo: Paint
    public let haloWidth: Double
    public let rightToLeft: Bool
}

/// Why a label candidate was not placed.
public enum LabelSuppression: String, Sendable, Equatable, CaseIterable {
    /// Below the density's rank limit for this view (counted, not listed).
    case rankFiltered
    /// No name in any requested language and no provider label.
    case noName
    /// An area without a provider label anchor (no centroid is invented).
    case noAnchor
    /// The feature is drawn but its label anchor lies outside the frame.
    case outsideView
    /// The provider anchor does not fall inside the projected area.
    case anchorOutsideArea
    /// The text is wider than the area it names.
    case doesNotFit
    /// Every allowed position overlaps a placed label, a point marker or the frame edge.
    case collision
    /// Already named in the other hemisphere of a twin-hemisphere map.
    case repeated
}

/// A label candidate that was not placed, and why.
public struct SuppressedLabel: Sendable, Equatable {
    public let layer: String
    public let feature: FeatureID?
    public let text: String?
    public let reason: LabelSuppression
}

/// Per-layer label outcome.
public struct LayerLabelReceipt: Sendable, Equatable {
    public let id: String
    public let labelClass: String
    public let candidates: Int
    public let placed: Int
    public let suppressed: [LabelSuppression: Int]
    /// Placed labels by name source (`names.localized.de`, `names.label`, ...).
    public let nameKeys: [String: Int]
    /// Placed labels whose name fell back past the requested locale.
    public let fallbacks: Int
    /// Placed labels with at least one estimated (script-average) advance.
    public let estimatedWidths: Int
    /// Placed labels that skipped a requested field (no elevation, no IATA code).
    public let missingFields: Int
}

/// The label pass of a resolved map.
public struct LabelReceipt: Sendable, Equatable {
    public let locale: String?
    public let fallbackLocales: [String]
    public let density: LabelPolicy.Density
    public let padding: Double
    /// Log2 of the map scale relative to a full-width world; raises rank limits for regional views.
    public let zoom: Double
    public let fonts: [String]
    public let layers: [LayerLabelReceipt]
    public let suppressedLabels: [SuppressedLabel]
}

// MARK: Label classes

struct LabelClass: Sendable {
    let name: String
    let face: LabelFontFace
    let size: Double
    let fill: Paint
    let halo: Paint
    let haloWidth: Double
}

enum LabelRole: String, Sendable {
    case country, subjectArea, place, peak, pointOfInterest, inputPoint

    var tier: Int {
        switch self {
        case .subjectArea: 0
        case .inputPoint: 1
        case .country: 2
        case .place: 3
        case .peak: 4
        case .pointOfInterest: 5
        }
    }
}

/// What the resolver hands to the placer for one labelled layer.
struct LabelSource {
    let layer: LayerSpec
    let role: LabelRole
    var features: [LabelFeature] = []
}

struct LabelFeature {
    let id: FeatureID?
    let properties: [String: PropertyValue]
    let authorText: String?
    let item: SceneItem?
    let isFocus: Bool
    let order: Int
}

// MARK: Placement

/// Deterministic greedy placement: candidates sorted by role tier and source
/// importance (ties broken by feature id), each tried at its allowed positions
/// in a fixed order; the first position free of placed labels, point markers
/// and the frame edge wins. One pass over every labelled layer.
struct LabelPlacer {
    let policy: LabelPolicy
    let frame: MapFrame
    let zoom: Double
    let overrides: [FeatureID: String]
    let projection: Projection
    var paints = ThemeDefinition.LabelPaints()
    var refinement: ThemeDefinition.Refinement?
    /// Lines that a name crosses only where it has no other place.
    var lines: [PlanarRect] = []

    struct Candidate {
        let source: Int
        let feature: LabelFeature
        let text: String
        let nameKey: String
        let fallback: Bool
        let missingFields: Int
        let labelClass: LabelClass
        let sortKey: [Double]
        let anchor: PlanarPoint
        /// Point labels: marker clearance; nil for area labels.
        let markerRadius: Double?
        /// Area labels: the projected polygon bounds the text must fit.
        let fitBox: PlanarRect?
    }

    func place(_ sources: [LabelSource], obstacles markers: [(FeatureID?, String, PlanarRect)]) -> ([PlacedLabel], LabelReceipt) {
        var candidates: [Candidate] = []
        var suppressed: [SuppressedLabel] = []
        var counts = sources.map { _ in [LabelSuppression: Int]() }
        var candidateCounts = sources.map { _ in 0 }
        let bonus = max(0, floor(zoom))
        let base: Double = switch policy.density { case .low: 1; case .normal: 3; case .high: 5 }

        for (si, source) in sources.enumerated() {
            for f in source.features {
                candidateCounts[si] += 1
                func suppress(_ r: LabelSuppression, _ text: String?) {
                    counts[si][r, default: 0] += 1
                    if r != .rankFiltered { suppressed.append(SuppressedLabel(layer: source.layer.id, feature: f.id, text: text, reason: r)) }
                }
                // Rank limit by density and zoom (the subject and author points are never rank-filtered).
                let rank: Double? = switch source.role {
                case .country: f.properties["cartography.LABELRANK"]?.doubleValue
                case .place, .peak, .pointOfInterest:
                    f.properties["cartography.SCALERANK"]?.doubleValue ?? f.properties["cartography.scalerank"]?.doubleValue
                case .subjectArea, .inputPoint: nil
                }
                if let rank, !f.isFocus, rank > base + 1 + bonus { suppress(.rankFiltered, nil); continue }

                guard let name = resolveName(f, source: source) else { suppress(.noName, nil); continue }
                guard let item = f.item else { suppress(.outsideView, name.text); continue }
                let cls = labelClass(source.role, f, rank: rank)
                let measure = TextMeasure.of(name.text, face: cls.face, size: cls.size)
                // Names are larger in the refined finish, so the highlighted area takes its place before its neighbours.
                var sortKey = [refinement != nil && f.isFocus ? 0 : Double(source.role.tier)]
                switch source.role {
                case .country:
                    sortKey += [rank ?? 10, f.properties["cartography.MIN_LABEL"]?.doubleValue ?? 10]
                case .place:
                    let capital = f.properties["classification.ADM0CAP"]?.integerValue == 1
                    sortKey += [capital ? 0 : 1, rank ?? 10, f.properties["cartography.LABELRANK"]?.doubleValue ?? 10,
                                -(f.properties["cartography.populationEstimate.POP_MAX"]?.doubleValue ?? 0)]
                case .peak:
                    sortKey += [rank ?? 10, -(f.properties["elevationMeters"]?.doubleValue ?? 0)]
                case .pointOfInterest:
                    sortKey += [rank ?? 10]
                case .inputPoint, .subjectArea:
                    sortKey += [Double(f.order)]
                }
                switch source.role {
                case .country, .subjectArea:
                    guard let anchorGeo = labelAnchor(f) else { suppress(.noAnchor, name.text); continue }
                    guard let anchor = projection.projected(ProjectableGeometry(.point(GeoPoint(anchorGeo)))).points.first, inFrame(anchor) else { suppress(.outsideView, name.text); continue }
                    guard let box = item.area.polygonBounds(containing: anchor) else { suppress(.anchorOutsideArea, name.text); continue }
                    let factor = policy.density == .high ? 1.4 : 1.0
                    if !f.isFocus, measure.width > box.width * factor || (measure.ascent + measure.descent) > box.height * 1.5 {
                        suppress(.doesNotFit, name.text); continue
                    }
                    candidates.append(Candidate(source: si, feature: f, text: name.text, nameKey: name.key, fallback: name.fallback,
                                                missingFields: name.missingFields, labelClass: cls, sortKey: sortKey, anchor: anchor, markerRadius: nil, fitBox: box))
                default:
                    guard let p = item.points.first, inFrame(p) else { suppress(.outsideView, name.text); continue }
                    let r = item.style.markerSize + item.style.strokeWidth / 2
                    candidates.append(Candidate(source: si, feature: f, text: name.text, nameKey: name.key, fallback: name.fallback,
                                                missingFields: name.missingFields, labelClass: cls, sortKey: sortKey, anchor: p, markerRadius: r, fitBox: nil))
                }
            }
        }

        candidates.sort { a, b in
            if a.sortKey != b.sortKey { return a.sortKey.lexicographicallyPrecedes(b.sortKey) }
            let fa = a.feature.id?.rawValue ?? "", fb = b.feature.id?.rawValue ?? ""
            if fa != fb { return fa < fb }
            return a.source < b.source
        }

        var grid = BoxGrid(cell: 32)
        var lineGrid = BoxGrid(cell: 32)
        for box in lines { lineGrid.insert(box, owner: Owner(feature: nil, layer: "line")) }
        for (fid, layer, box) in markers { grid.insert(box, owner: Owner(feature: fid, layer: layer)) }
        let limit = PlanarRect(x0: 1, y0: 1, x1: frame.width - 1, y1: frame.height - 1)
        var placed: [PlacedLabel] = []
        var placedBySource = sources.map { _ in 0 }
        var keys = sources.map { _ in [String: Int]() }
        var fallbacks = sources.map { _ in 0 }
        var estimated = sources.map { _ in 0 }
        var missing = sources.map { _ in 0 }

        for c in candidates {
            let layer = sources[c.source].layer.id
            let m = TextMeasure.of(c.text, face: c.labelClass.face, size: c.labelClass.size)
            let h = m.ascent + m.descent
            var chosen: (String, PlanarRect)?
            let places = positions(c, width: m.width, height: h)
            // First the places off the lines, then every place.
            for (name, box) in (c.markerRadius == nil || lines.isEmpty ? [] : places.filter { !lineGrid.intersects($0.1, ignoring: nil) }) + places {
                guard box.x0 >= limit.x0, box.y0 >= limit.y0, box.x1 <= limit.x1, box.y1 <= limit.y1 else { continue }
                let probe = box.inflated(by: policy.padding)
                let own = Owner(feature: c.feature.id, layer: layer)
                // Area labels yield only to labels; point labels also keep clear of every marker but their own.
                if grid.intersects(probe, ignoring: c.markerRadius != nil ? own : nil, labelsOnly: c.markerRadius == nil) { continue }
                chosen = (name, box)
                break
            }
            guard let (position, box) = chosen else {
                counts[c.source][.collision, default: 0] += 1
                suppressed.append(SuppressedLabel(layer: layer, feature: c.feature.id, text: c.text, reason: .collision))
                continue
            }
            grid.insert(box, owner: Owner(feature: c.feature.id, layer: "label:" + layer))
            placed.append(PlacedLabel(layer: layer, feature: c.feature.id, text: c.text, nameKey: c.nameKey, position: position,
                                      x: (box.x0 + box.x1) / 2, y: box.y0 + m.ascent, box: box,
                                      family: c.labelClass.face.family, weight: c.labelClass.face.weight, size: c.labelClass.size,
                                      fill: c.labelClass.fill, halo: c.labelClass.halo, haloWidth: c.labelClass.haloWidth,
                                      rightToLeft: m.rightToLeft))
            placedBySource[c.source] += 1
            keys[c.source][c.nameKey, default: 0] += 1
            if c.fallback { fallbacks[c.source] += 1 }
            if m.estimatedScalars > 0 { estimated[c.source] += 1 }
            if c.missingFields > 0 { missing[c.source] += 1 }
        }

        let layers = sources.enumerated().map { i, s in
            LayerLabelReceipt(id: s.layer.id, labelClass: s.role.rawValue, candidates: candidateCounts[i], placed: placedBySource[i],
                              suppressed: counts[i], nameKeys: keys[i], fallbacks: fallbacks[i], estimatedWidths: estimated[i], missingFields: missing[i])
        }
        let fonts = (refinement == nil ? [LabelFontFace.regular, .semibold] : [.interRegular, .interSemibold]).map { "\($0.family) \($0.weight) sha256:\($0.sha256)" }
        return (placed, LabelReceipt(locale: policy.locale, fallbackLocales: policy.fallbackLocales, density: policy.density,
                                     padding: policy.padding, zoom: zoom, fonts: fonts, layers: layers, suppressedLabels: suppressed))
    }

    // MARK: Names

    struct NameChoice {
        let text: String
        let key: String
        let fallback: Bool
        var missingFields = 0
    }

    /// Override, then the requested locale and fallbacks (exact tag, Chinese script, language),
    /// then the provider's original label. Elevation is appended when the layer asks for it.
    func resolveName(_ f: LabelFeature, source: LabelSource) -> NameChoice? {
        var choice: NameChoice?
        if let text = f.authorText {
            choice = NameChoice(text: text, key: "input", fallback: false)
        } else if let id = f.id, let text = overrides[id] {
            choice = NameChoice(text: text, key: "override", fallback: false)
        } else {
            let chain = [policy.locale].compactMap { $0 } + policy.fallbackLocales
            outer: for (i, tag) in chain.enumerated() {
                for k in LanguageTag.candidates(tag) {
                    if let text = f.properties["names.localized.\(k)"]?.stringValue, !text.isEmpty {
                        choice = NameChoice(text: text, key: "names.localized.\(k)", fallback: i > 0)
                        break outer
                    }
                }
            }
            if choice == nil, let text = f.properties["names.label"]?.stringValue, !text.isEmpty {
                choice = NameChoice(text: text, key: "names.label", fallback: policy.locale != nil)
            }
        }
        guard let c = choice else { return nil }
        // Further fields in order; an absent value is skipped (no stray separator, no invented code).
        var text = c.text, missing = 0
        for field in source.layer.labels.fields.dropFirst() {
            switch field {
            case .elevation:
                if let e = f.properties["elevationMeters"]?.doubleValue, e.isFinite { text += " \(Int(e.rounded())) m" } else { missing += 1 }
            case .iata:
                if let code = f.properties["identifiers.iata"]?.stringValue, !code.isEmpty { text += " (\(code))" } else { missing += 1 }
            case .name:
                break
            }
        }
        return NameChoice(text: text, key: c.key, fallback: c.fallback, missingFields: missing)
    }

    func labelAnchor(_ f: LabelFeature) -> GeoCoordinate? {
        guard let lon = f.properties["labelAnchor.longitude"]?.doubleValue,
              let lat = f.properties["labelAnchor.latitude"]?.doubleValue else { return nil }
        return try? GeoCoordinate(longitude: lon, latitude: lat)
    }

    func labelClass(_ role: LabelRole, _ f: LabelFeature, rank: Double?) -> LabelClass {
        if let refinement { return refinedClass(role, f, rank: rank, refinement) }
        let ink = paints.ink
        switch role {
        case .subjectArea:
            return LabelClass(name: "subject", face: .semibold, size: 12, fill: paints.subject, halo: paints.halo, haloWidth: 2.5)
        case .country:
            let size: Double = switch rank ?? 10 { case ...2: 11; case ...4: 10; default: 9 }
            return LabelClass(name: "country", face: .semibold, size: size, fill: paints.country, halo: paints.halo, haloWidth: 2)
        case .place:
            let capital = f.properties["classification.ADM0CAP"]?.integerValue == 1
            return capital ? LabelClass(name: "capital", face: .semibold, size: 9, fill: ink, halo: paints.halo, haloWidth: 2)
                           : LabelClass(name: "place", face: .regular, size: 8.5, fill: ink, halo: paints.halo, haloWidth: 2)
        case .peak:
            return LabelClass(name: "peak", face: .regular, size: 8, fill: paints.peak, halo: paints.halo, haloWidth: 2)
        case .pointOfInterest:
            return LabelClass(name: "poi", face: .regular, size: 8, fill: paints.pointOfInterest, halo: paints.halo, haloWidth: 2)
        case .inputPoint:
            return LabelClass(name: "input", face: .semibold, size: 9.5, fill: paints.input, halo: paints.halo, haloWidth: 2)
        }
    }

    /// The classes of the refined finish: larger, and white without a halo on the highlighted area.
    private func refinedClass(_ role: LabelRole, _ f: LabelFeature, rank: Double?, _ refinement: ThemeDefinition.Refinement) -> LabelClass {
        func name(_ name: String, _ face: LabelFontFace, _ size: Double, _ fill: Paint) -> LabelClass {
            LabelClass(name: name, face: face, size: size, fill: fill, halo: paints.halo, haloWidth: 2.5)
        }
        switch role {
        case .subjectArea, .country:
            let rank = rank ?? 10, size = role == .subjectArea ? 13.0 : rank <= 2 ? 12 : rank <= 4 ? 11.5 : 11
            if f.isFocus { return LabelClass(name: "focus", face: .interSemibold, size: size, fill: refinement.onFocus, halo: .none, haloWidth: 0) }
            return name(role == .subjectArea ? "subject" : "country", .interSemibold, size, role == .subjectArea ? paints.subject : paints.country)
        case .place:
            let capital = f.properties["classification.ADM0CAP"]?.integerValue == 1
            return name(capital ? "capital" : "place", capital ? .interSemibold : .interRegular, capital ? 11 : 10.5, paints.ink)
        case .peak: return name("peak", .interRegular, 10.5, paints.peak)
        case .pointOfInterest: return name("poi", .interRegular, 10.5, paints.pointOfInterest)
        case .inputPoint: return name("input", .interSemibold, 11.5, paints.input)
        }
    }

    // MARK: Geometry

    func inFrame(_ p: PlanarPoint) -> Bool { p.x >= 0 && p.y >= 0 && p.x <= frame.width && p.y <= frame.height }

    /// Allowed positions in preference order.
    func positions(_ c: Candidate, width w: Double, height h: Double) -> [(String, PlanarRect)] {
        let p = c.anchor
        guard let r = c.markerRadius else {
            return [("center", PlanarRect(x0: p.x - w / 2, y0: p.y - h / 2, x1: p.x + w / 2, y1: p.y + h / 2))]
        }
        let d = r + (refinement == nil ? 1.5 : 3), k = d * 0.7071
        func rect(_ x0: Double, _ y0: Double) -> PlanarRect { PlanarRect(x0: x0, y0: y0, x1: x0 + w, y1: y0 + h) }
        return [
            ("E", rect(p.x + d, p.y - h / 2)),
            ("W", rect(p.x - d - w, p.y - h / 2)),
            ("NE", rect(p.x + k, p.y - k - h)),
            ("SE", rect(p.x + k, p.y + k)),
            ("NW", rect(p.x - k - w, p.y - k - h)),
            ("SW", rect(p.x - k - w, p.y + k)),
            ("N", rect(p.x - w / 2, p.y - d - h)),
            ("S", rect(p.x - w / 2, p.y + d)),
        ]
    }
}

struct Owner: Equatable {
    let feature: FeatureID?
    let layer: String
}

/// A uniform grid over boxes for collision queries.
struct BoxGrid {
    let cell: Double
    var boxes: [(PlanarRect, Owner)] = []
    var cells: [Int64: [Int]] = [:]

    init(cell: Double) { self.cell = cell }

    private func keys(_ r: PlanarRect) -> [Int64] {
        let x0 = Int64(floor(r.x0 / cell)), x1 = Int64(floor(r.x1 / cell))
        let y0 = Int64(floor(r.y0 / cell)), y1 = Int64(floor(r.y1 / cell))
        var out: [Int64] = []
        for x in x0...x1 { for y in y0...y1 { out.append((x << 32) ^ (y & 0xFFFF_FFFF)) } }
        return out
    }

    mutating func insert(_ r: PlanarRect, owner: Owner) {
        boxes.append((r, owner))
        for k in keys(r) { cells[k, default: []].append(boxes.count - 1) }
    }

    func intersects(_ r: PlanarRect, ignoring own: Owner?, labelsOnly: Bool = false) -> Bool {
        for k in keys(r) {
            for i in cells[k] ?? [] {
                let (b, owner) = boxes[i]
                if let own, owner == own { continue }
                if labelsOnly, !owner.layer.hasPrefix("label:") { continue }
                if b.x0 < r.x1, r.x0 < b.x1, b.y0 < r.y1, r.y0 < b.y1 { return true }
            }
        }
        return false
    }
}

extension PlanarRect {
    func inflated(by d: Double) -> PlanarRect { PlanarRect(x0: x0 - d, y0: y0 - d, x1: x1 + d, y1: y1 + d) }
}

extension PlanarGeometry {
    /// The bounds of the polygon whose outer ring contains `p` (even-odd over that polygon's rings).
    func polygonBounds(containing p: PlanarPoint) -> PlanarRect? {
        for polygon in polygons {
            var inside = false
            for ring in polygon where ring.count >= 3 {
                var j = ring.count - 1
                for i in 0..<ring.count {
                    let a = ring[i], b = ring[j]
                    if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                    j = i
                }
            }
            guard inside, let outer = polygon.first else { continue }
            var r = PlanarRect(x0: .infinity, y0: .infinity, x1: -.infinity, y1: -.infinity)
            for q in outer { r.x0 = min(r.x0, q.x); r.y0 = min(r.y0, q.y); r.x1 = max(r.x1, q.x); r.y1 = max(r.y1, q.y) }
            return r
        }
        return nil
    }
}

