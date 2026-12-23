// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyNaturalEarth
import CartographyProjection

extension MapResolver {
    /// The two hemisphere centres of a twin-hemisphere world split at `dividingMeridian`
    /// (and its antimeridian): west first.
    static func twinCenters(_ dividingMeridian: Double) throws(MapError) -> [GeoCoordinate] {
        func wrap(_ lon: Double) -> Double { lon > 180 ? lon - 360 : (lon < -180 ? lon + 360 : lon) }
        do {
            return [try GeoCoordinate(longitude: wrap(dividingMeridian - 90), latitude: 0),
                    try GeoCoordinate(longitude: wrap(dividingMeridian + 90), latitude: 0)]
        } catch {
            throw .invalid("twin hemispheres: \(error)")
        }
    }

    /// Resolves a twin-hemisphere world: each half of the frame shows one
    /// hemisphere, resolved as its own hemisphere map (same subject, layers,
    /// theme and labels), then placed side by side. A feature on both
    /// hemispheres is drawn in both and labelled once (west first).
    func resolveTwin(_ spec: MapSpec, dividingMeridian: Double) throws(MapError) -> ResolvedMap {
        guard case .automatic(let goal) = spec.projection else {
            throw .invalid("twin hemispheres take projection automatic: goal equalArea gives Lambert azimuthal equal-area, reference and globe give orthographic")
        }
        let paneFrame = try MapFrame(width: spec.frame.width / 2, height: spec.frame.height, unit: spec.frame.unit, padding: spec.frame.padding)
        var paneDecorations: [Decoration] = []
        var legends: [(InsetCorner, String?)] = []
        for d in spec.decorations {
            switch d {
            case .water, .graticule, .sphereOutline: paneDecorations.append(d)
            case .legend(let corner, let title): legends.append((corner, title))
            case .locatorInset: throw .invalid("a locator inset needs a regional view (bounds or fitSubject extent)")
            }
        }
        var panes: [ResolvedMap] = []
        for center in try Self.twinCenters(dividingMeridian) {
            let projection: ProjectionRequest = goal == .equalArea ? .azimuthalEqualArea(center: center) : .orthographic(center: center)
            let pane = MapSpec(schemaVersion: spec.schemaVersion, preset: spec.preset, subject: spec.subject, extent: .hemisphere(center: center),
                               focus: spec.focus, projection: projection, layers: spec.layers, frame: paneFrame, theme: spec.theme,
                               labels: spec.labels, decorations: paneDecorations, data: nil)
            panes.append(try resolve(pane))
        }
        let dx = spec.frame.width / 2
        let west = panes[0], east = panes[1]
        var items = west.scene.items + east.scene.items.map { $0.translated(dx: dx) }

        // Labels: west first; a feature already named in the west keeps that one label.
        var labels = west.scene.labels
        var named = Set(labels.compactMap(\.feature))
        var repeated: [String: Int] = [:]
        var repeatedLabels: [SuppressedLabel] = []
        for label in east.scene.labels {
            if let f = label.feature, named.contains(f) {
                repeated[label.layer, default: 0] += 1
                repeatedLabels.append(SuppressedLabel(layer: label.layer, feature: f, text: label.text, reason: .repeated))
                continue
            }
            if let f = label.feature { named.insert(f) }
            labels.append(label.translated(dx: dx))
        }

        // Legend over the whole frame; map labels under it give way.
        var diagnostics = west.diagnostics
        for d in east.diagnostics where !diagnostics.contains(d) { diagnostics.append(d) }
        var covered: [String: Int] = [:]
        var coveredLabels: [SuppressedLabel] = []
        var legendLabels: [PlacedLabel] = []
        for (corner, title) in legends {
            let theme = try ThemeDefinition.resolve(spec.theme)
            var entries: [(String, LayerSpec.Portrayal, ResolvedStyle)] = []
            for (i, layer) in spec.layers.enumerated() where west.layers[i].drawn + east.layers[i].drawn > 0 {
                guard let text = layer.legendText,
                      let item = items.first(where: { $0.layer == layer.id && !$0.isFocus }) ?? items.first(where: { $0.layer == layer.id }) else { continue }
                entries.append((text, layer.portrayal, item.style))
            }
            guard !entries.isEmpty else {
                diagnostics.append("legend omitted: no drawn layer is listed")
                continue
            }
            let (legendItems, texts, box) = try legend(corner: corner, title: title, entries: entries, frame: spec.frame, theme: theme)
            items += legendItems
            legendLabels += texts
            labels.removeAll { label in
                guard label.box.x0 < box.x1, box.x0 < label.box.x1, label.box.y0 < box.y1, box.y0 < label.box.y1 else { return false }
                covered[label.layer, default: 0] += 1
                coveredLabels.append(SuppressedLabel(layer: label.layer, feature: label.feature, text: label.text, reason: .collision))
                return true
            }
        }

        // Receipts: a feature counts as drawn when either hemisphere draws it.
        var receipts: [LayerReceipt] = []
        for (i, layer) in spec.layers.enumerated() {
            let w = west.layers[i], e = east.layers[i]
            let layerItems = items.filter { $0.layer == layer.id }
            var ids = Set<FeatureID>()
            var anonymous = false
            for item in layerItems { if let f = item.feature { ids.insert(f) } else { anonymous = true } }
            let drawn = ids.count + (anonymous ? 1 : 0)
            receipts.append(LayerReceipt(id: w.id, source: w.source, selected: w.selected, drawn: drawn,
                                         clippedAway: max(0, w.selected - drawn), omitted: w.omitted && e.omitted,
                                         filteredOut: w.filteredOut, filterUnknown: w.filterUnknown))
        }
        let labelReceipt = west.labels.map { wr in
            Self.mergedLabels(wr, east.labels, repeated: repeated, covered: covered, extra: repeatedLabels + coveredLabels)
        }
        func automatic(_ p: ResolvedProjection, shift: Double) -> ResolvedProjection {
            ResolvedProjection(kind: p.kind, rotation: p.rotation, scale: p.scale, translate: [p.translate[0] + shift, p.translate[1]],
                               clipAngle: p.clipAngle, clipExtent: p.clipExtent, chosenAutomatically: true)
        }
        let projections = [automatic(west.projection, shift: 0), automatic(east.projection, shift: dx)]
        return ResolvedMap(spec: spec, scene: MapScene(frame: spec.frame, items: items, labels: labels + legendLabels),
                           projection: projections[0], panes: projections, subjectFeatures: west.subjectFeatures, layers: receipts,
                           catalogID: catalogID, labels: labelReceipt, data: nil, diagnostics: diagnostics)
    }

    static func mergedLabels(_ w: LabelReceipt, _ e: LabelReceipt?, repeated: [String: Int], covered: [String: Int],
                             extra: [SuppressedLabel]) -> LabelReceipt {
        guard let e else { return w }
        var layers: [LayerLabelReceipt] = []
        for (a, b) in zip(w.layers, e.layers) {
            var suppressed = a.suppressed.merging(b.suppressed, uniquingKeysWith: +)
            let dropped = (repeated[a.id] ?? 0) + (covered[a.id] ?? 0)
            if let r = repeated[a.id] { suppressed[.repeated, default: 0] += r }
            if let c = covered[a.id] { suppressed[.collision, default: 0] += c }
            layers.append(LayerLabelReceipt(id: a.id, labelClass: a.labelClass, candidates: a.candidates + b.candidates,
                                            placed: a.placed + b.placed - dropped, suppressed: suppressed,
                                            nameKeys: a.nameKeys.merging(b.nameKeys, uniquingKeysWith: +),
                                            fallbacks: a.fallbacks + b.fallbacks, estimatedWidths: a.estimatedWidths + b.estimatedWidths,
                                            missingFields: a.missingFields + b.missingFields))
        }
        return LabelReceipt(locale: w.locale, fallbackLocales: w.fallbackLocales, density: w.density, padding: w.padding, zoom: w.zoom,
                            fonts: w.fonts, layers: layers, suppressedLabels: w.suppressedLabels + e.suppressedLabels + extra)
    }
}

extension PlanarGeometry {
    func translated(dx: Double) -> PlanarGeometry {
        func m(_ p: PlanarPoint) -> PlanarPoint { PlanarPoint(x: p.x + dx, y: p.y) }
        return PlanarGeometry(points: points.map(m), lines: lines.map { $0.map(m) }, polygons: polygons.map { $0.map { $0.map(m) } })
    }
}

extension SceneItem {
    func translated(dx: Double) -> SceneItem {
        SceneItem(kind: kind, layer: layer, feature: feature, isFocus: isFocus, area: area.translated(dx: dx),
                  outline: outline.translated(dx: dx), points: points.map { PlanarPoint(x: $0.x + dx, y: $0.y) }, style: style)
    }
}

extension PlacedLabel {
    func translated(dx: Double) -> PlacedLabel {
        PlacedLabel(layer: layer, feature: feature, text: text, nameKey: nameKey, position: position, x: x + dx, y: y,
                    box: PlanarRect(x0: box.x0 + dx, y0: box.y0, x1: box.x1 + dx, y1: box.y1), family: family, weight: weight,
                    size: size, fill: fill, halo: halo, haloWidth: haloWidth, rightToLeft: rightToLeft)
    }
}
