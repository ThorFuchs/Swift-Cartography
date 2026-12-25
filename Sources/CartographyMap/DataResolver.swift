// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyNaturalEarth
import CartographyProjection
import Foundation

/// A data layer whose regions are bound to geometry.
struct BoundData {
    let layer: DataLayer
    /// One entry per row of a regional type, in row order; empty for the others.
    let regions: [(FeatureID, GeoGeometry)]
}

/// What a data layer adds to the scene.
struct DataDrawing {
    var items: [SceneItem] = []
    /// Texts that belong to the marks (ring distances), drawn whatever the label policy.
    var texts: [PlacedLabel] = []
    var labels: [LabelFeature] = []
    var obstacles: [PlanarRect] = []
    var legend: DataLegendBuilder?
    var receipt: DataReceipt
}

extension MapResolver {
    // MARK: Binding and view

    func bind(_ layer: DataLayer) throws(MapError) -> BoundData {
        let regions: [DataRegion] = switch layer.content {
        case .choropleth(let rows, _): rows.map(\.region)
        case .bivariateChoropleth(let rows, _, _, _): rows.map(\.region)
        default: []
        }
        let refs = regions.compactMap { if case .catalog(let ref) = $0 { ref } else { nil } }
        let features = refs.isEmpty ? [] : try resolveSubject(.features(refs))
        guard features.count == refs.count else { throw .invalid("data: two rows name the same region") }
        var next = features.makeIterator()
        var bound: [(FeatureID, GeoGeometry)] = []
        for region in regions {
            switch region {
            case .catalog:
                let f = next.next()!
                bound.append((f.id, f.geometry.geoGeometry))
            case .area(let id, let geometry):
                guard Self.isAreal(geometry) else { throw .invalid("data: region \(id) needs areal geometry") }
                bound.append((Self.dataID(id), try Self.checkedTopology(geometry, "data region \(id)")))
            }
        }
        return BoundData(layer: layer, regions: bound)
    }

    static func dataID(_ id: String) -> FeatureID { FeatureID("data:\(id)") }

    /// The declaration with its data view made concrete: `fitData` becomes bounds around the data
    /// (or the world), and distance rings get the projection they need. The geometry, when given,
    /// is what the frame shows instead.
    func dataView(_ spec: MapSpec, _ data: BoundData) throws(MapError) -> (MapSpec, GeoGeometry?) {
        var extent = spec.extent, projection = spec.projection
        var fit: GeoGeometry?
        if case .distanceRings(let center, let sites, let rings) = data.layer.content {
            switch projection {
            case .automatic: projection = .azimuthalEquidistant(center: center.coordinate)
            case .azimuthalEquidistant(let c) where c == center.coordinate: break
            default: throw .invalid("data: distanceRings needs projection automatic or azimuthalEquidistant on its centre; elsewhere the rings would not be true distances")
            }
            if case .fitData = extent {
                let reach = max(rings.last ?? 0, sites.map { Self.distance(center.coordinate, $0.coordinate) }.max() ?? 0) * 1.08
                if reach < DataLayer.maximumDistance { fit = try Self.ring(around: center.coordinate, kilometres: max(reach, 1)) } else { extent = .world }
            }
        } else if case .fitData = extent {
            extent = try Self.paddedBounds(try Self.dataGeometry(data)).map { .bounds($0) } ?? .world
        }
        return (MapSpec(schemaVersion: spec.schemaVersion, preset: spec.preset, subject: spec.subject, extent: extent, focus: spec.focus,
                        projection: projection, layers: spec.layers, frame: spec.frame, theme: spec.theme, labels: spec.labels,
                        decorations: spec.decorations, data: spec.data), fit)
    }

    static func dataGeometry(_ data: BoundData) throws(MapError) -> GeoGeometry {
        func points(_ c: [GeoCoordinate]) -> GeoGeometry { .multiPoint(c.map { GeoPoint($0) }) }
        switch data.layer.content {
        case .choropleth, .bivariateChoropleth: return .collection(data.regions.map(\.1))
        case .densityContours(let p, _, _), .hexbin(let p, _, _): return points(p)
        case .boundingBoxes(let rows):
            var parts: [GeoGeometry] = []
            for row in rows { parts.append(try extentPlace(row.bounds)) }
            return .collection(parts)
        case .gridContours(let g, _), .gridRaster(let g, _): return try extentPlace(g.bounds)
        case .voronoi(let s): return points(s.map(\.coordinate))
        case .valuedRoute:
            var paths: [GeoPath] = []
            for (_, way) in data.layer.content.routes {
                do { paths.append(try GeoPath(way.map(\.coordinate), edges: .greatCircle)) } catch { throw .invalid("data: route: \(error)") }
            }
            return .multiPath(paths)
        case .vectorArrows(let v, _): return points(v.map(\.coordinate))
        case .spikes(let s, _), .proportionalSymbols(let s, _): return points(s.map(\.coordinate))
        case .distanceRings(let c, let s, _): return points([c.coordinate] + s.map(\.coordinate))
        }
    }

    /// The box around `geometry` with 8 % more on every side and at least 2° in each direction;
    /// nil when it spans more than 200° of longitude (the world shows it better).
    static func paddedBounds(_ geometry: GeoGeometry) throws(MapError) -> BoundsSpec? {
        guard case .region(let west, let east, let south, let north) = geometry.sphericalBounds else { throw .emptyResult("the data has no extent") }
        let span = west <= east ? east - west : east - west + 360
        guard span <= 200 else { return nil }
        let dx = max(span * 0.08, 1 - span / 2), dy = max((north - south) * 0.08, 1 - (north - south) / 2)
        func wrap(_ v: Double) -> Double { v > 180 ? v - 360 : v < -180 ? v + 360 : v }
        let w = wrap(west - dx), e = wrap(east + dx)
        return try BoundsSpec(west: w, south: max(-90, south - dy), east: e, north: min(90, north + dy), longitudeMode: w < e ? .normal : .crossesAntimeridian)
    }

    // MARK: Drawing

    func draw(_ data: BoundData, projection: Projection, spec: MapSpec, theme: ThemeDefinition) throws(MapError) -> DataDrawing {
        let content = data.layer.content, rows = content.rowCount, refined = theme.refinement != nil
        let colors = theme.data, color = data.layer.color ?? colors.accent
        var out = DataDrawing(receipt: DataReceipt(type: content.type, rows: rows, drawn: 0, clipped: 0, missing: 0))
        var legend: DataLegendBuilder?
        if case .shown(_, let title, let unit) = data.layer.legend { legend = DataLegendBuilder(title: title ?? Self.defaultTitle(content), unit: unit, theme: theme) }
        var drawn = 0, missing = 0

        func position(_ c: GeoCoordinate, from p: Projection? = nil) -> PlanarPoint? {
            (p ?? projection).projected(ProjectableGeometry(.point(GeoPoint(c)))).points.first
        }
        func style(fill: Paint = .none, stroke: Paint = .none, width: Double = 0, opacity: Double = 1, marker: Double = 0) -> ResolvedStyle {
            ResolvedStyle(fill: fill, stroke: stroke, strokeWidth: width, opacity: opacity, markerSize: marker)
        }
        func item(_ kind: SceneItem.Kind, _ id: FeatureID? = nil, area: PlanarGeometry = PlanarGeometry(), lines: [[PlanarPoint]] = [],
                  points: [PlanarPoint] = [], _ style: ResolvedStyle) -> SceneItem {
            SceneItem(kind: kind, layer: DataLayer.layerID, feature: id, isFocus: false, area: area, outline: PlanarGeometry(lines: lines), points: points, style: style)
        }
        func name(_ text: String, _ id: FeatureID?, _ item: SceneItem) {
            out.labels.append(LabelFeature(id: id, properties: [:], authorText: text, item: item, isFocus: false, order: out.labels.count))
        }
        func regions(_ fill: (Int) -> Paint) throws(MapError) {
            for (i, (id, geometry)) in data.regions.enumerated() {
                let s = style(fill: fill(i), stroke: colors.edge, width: refined ? 0.9 : 0.5)
                guard let region = try portray(geometry, as: .area, layer: DataLayer.layerID, feature: id, focus: false, style: s, projection: projection) else { continue }
                out.items.append(region)
                drawn += 1
            }
        }

        switch content {
        case .choropleth(let values, let scale):
            let bound = try BoundScale(scale, values: values.compactMap(\.value), palette: colors)
            try regions { i in
                guard let v = values[i].value else { missing += 1; return bound.missing }
                return bound.color(v)
            }
            if values.contains(where: { $0.value != nil }) { legend?.scale(bound) }
            if values.contains(where: { $0.value == nil }) { legend?.swatch(bound.missing, "No data") }

        case .bivariateChoropleth(let values, let classes, let names, let own):
            let palette = own.isEmpty ? colors.bivariate(classes) : own
            try regions { palette[values[$0].b][values[$0].a] }
            legend?.matrix(palette, a: names.a, b: names.b)

        case .densityContours(let points, let bandwidth, let levels):
            // Points beyond the frame still raise the density inside it.
            let open = projection.clipped(to: nil)
            drawn = points.count { position($0) != nil }
            guard drawn > 0 else { break }
            let width = spec.frame.width, height = spec.frame.height
            let density = PlanarDensity(points.compactMap { position($0, from: open) }, bandwidth: bandwidth, width: width, height: height)
            let step = min(max(2, bandwidth / 6), max(width, height) / 100)
            let field = PlanarField(width: width, height: height, step: step, inDomain: { Self.earth(projection, $0, $1) != nil }, value: density.value)
            let steps = (0..<levels).map { OKLab.sample(colors.sequential, (Double($0) + 0.5) / Double(levels)) }
            let shares = (1...levels).map { Double($0) / Double(levels + 1) }
            for (share, color) in zip(shares, steps) {
                let (area, lines) = field.region(atLeast: share)
                if !area.isEmpty { out.items.append(item(.area, area: area, lines: lines, style(fill: color, stroke: refined ? .none : colors.edge, width: refined ? 0 : 0.4, opacity: 0.85))) }
            }
            func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
            legend?.levels(steps, first: percent(shares[0]), last: percent(shares[levels - 1]))

        case .hexbin(let points, let radius, let scale):
            let visible = points.compactMap { position($0) }
            drawn = visible.count
            let bins = Self.hexagons(visible, radius: radius)
            let bound = try BoundScale(scale, values: bins.map { Double($0.count) }, includesZero: true, palette: colors)
            for bin in bins {
                let hexagon = (0..<6).map { k in
                    let a = Double.pi / 3 * Double(k)
                    return PlanarPoint(x: bin.center.x + sin(a) * radius, y: bin.center.y - cos(a) * radius)
                }
                out.items.append(item(.area, area: PlanarGeometry(polygons: [[hexagon]]), lines: [hexagon + [hexagon[0]]],
                                      style(fill: bound.color(Double(bin.count)), stroke: colors.edge, width: refined ? 1.2 : 0.5)))
            }
            if !bins.isEmpty { legend?.scale(bound, count: true) }

        case .boundingBoxes(let boxes):
            for (i, box) in boxes.enumerated() {
                let id = Self.dataID(box.name), place = try Self.extentPlace(box.bounds)
                let area = projection.projected(ProjectableGeometry(place))
                guard !area.polygons.isEmpty else { continue }
                let lines = projection.projected(ProjectableGeometry(Self.outline(place))).lines
                let paint = data.layer.color ?? (boxes.count <= colors.categorical.count ? colors.categorical[i] : color)
                out.items.append(item(.area, id, area: area, style(fill: paint, opacity: refined ? 0.16 : 0.14)))
                out.items.append(item(.line, id, lines: lines, style(stroke: paint, width: 1.4)))
                drawn += 1
                // The name stands inside the north-western corner.
                if let corner = try position(Self.coordinate(box.bounds.west, box.bounds.north)) {
                    name(box.name, id, item(.point, id, points: [refined ? PlanarPoint(x: corner.x + 4, y: corner.y + 14) : PlanarPoint(x: corner.x + 1, y: corner.y + 8)], style()))
                }
            }

        case .gridContours(let grid, let scale):
            let bound = try BoundScale(scale, values: grid.values, palette: colors).banded(grid.values)
            guard case .classes(let breaks) = bound.mapping else { break }
            let width = spec.frame.width, height = spec.frame.height
            func value(_ x: Double, _ y: Double) -> Double? {
                Self.earth(projection, x, y).flatMap { grid.value(longitude: $0.longitude, latitude: $0.latitude) }
            }
            let field = PlanarField(width: width, height: height, step: max(2, (width * height / 90_000).squareRoot()),
                                    inDomain: { value($0, $1) != nil }, value: { value($0, $1) ?? .nan })
            for (level, color) in zip([-Double.infinity] + breaks, bound.colors) {
                let (area, lines) = field.region(atLeast: level)
                if !area.isEmpty { out.items.append(item(.area, area: area, lines: lines, style(fill: color, stroke: refined ? .none : colors.edge, width: refined ? 0 : 0.4))) }
            }
            drawn = try Self.samples(grid).count { position($0) != nil }
            if !out.items.isEmpty { legend?.scale(bound) }

        case .gridRaster(let grid, let scale):
            let bound = try BoundScale(scale, values: grid.values, palette: colors)
            let span = grid.bounds.longitudeSpan, w = span / Double(grid.columns), h = (grid.bounds.north - grid.bounds.south) / Double(grid.rows)
            for (i, v) in grid.values.enumerated() {
                let column = Double(i % grid.columns), row = Double(i / grid.columns)
                let north = i / grid.columns == 0 ? grid.bounds.north : grid.bounds.north - row * h
                let south = i / grid.columns == grid.rows - 1 ? grid.bounds.south : grid.bounds.north - (row + 1) * h
                let area = projection.projected(ProjectableGeometry(try Self.cell(west: grid.bounds.west + column * w, span: w, south: south, north: north)))
                guard !area.polygons.isEmpty else { continue }
                // A thin edge in the cell's own colour closes the gaps between neighbours.
                let paint = bound.color(v)
                out.items.append(item(.area, area: area, lines: area.polygons.flatMap { $0.map { $0 + [$0[0]] } }, style(fill: paint, stroke: paint, width: 0.8)))
                drawn += 1
            }
            if drawn > 0 { legend?.scale(bound) }

        case .voronoi(let sites):
            let earth = projection.projected(.sphere).polygons.first?.first ?? []
            var placed: [(NamedSite, PlanarPoint)] = []
            for site in sites { if let p = position(site.coordinate) { placed.append((site, p)) } }
            let cells = try Self.voronoi(placed.map(\.1), names: placed.map(\.0.name), within: earth)
            for (i, ((site, own), cell)) in zip(placed, cells).enumerated() where cell.count >= 3 {
                // Only edges halfway to another site are borders; the rest is the edge of the map.
                let borders = zip(cell, cell.dropFirst() + [cell[0]]).filter { a, b in
                    let x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, d = hypot(x - own.x, y - own.y)
                    return placed.indices.contains { $0 != i && hypot(x - placed[$0].1.x, y - placed[$0].1.y) - d < 1e-6 }
                }.map { [$0, $1] }
                out.items.append(item(.area, Self.dataID(site.name), area: PlanarGeometry(polygons: [[cell]]), lines: borders, style(stroke: color, width: refined ? 1.2 : 1, opacity: refined ? 0.55 : 1)))
            }
            for (site, p) in placed {
                let id = Self.dataID(site.name), dot = item(.point, id, points: [p], refined ? style(fill: color, stroke: colors.edge, width: 1.6, marker: 4.4) : style(fill: color, stroke: colors.edge, width: 0.8, marker: 3))
                out.items.append(dot)
                name(site.name, id, dot)
            }
            drawn = placed.count

        case .valuedRoute(_, let scale):
            let routes = content.routes
            var lineColors = colors
            if refined { lineColors.sequential = theme.refinedLineScale }
            // The last value of a route has no segment, so it does not widen the scale.
            let bound = try BoundScale(scale, values: routes.flatMap { $0.1.dropLast().map(\.value) }, palette: lineColors)
            var segments: [SceneItem] = []
            for (route, way) in routes {
                var visible = 0
                for (a, b) in zip(way, way.dropFirst()) {
                    let path: GeoPath
                    do { path = try GeoPath([a.coordinate, b.coordinate], edges: .greatCircle) } catch { throw .invalid("data: route \(route): \(error)") }
                    let lines = projection.projected(ProjectableGeometry(.path(path))).lines
                    guard !lines.isEmpty else { continue }
                    visible += 1
                    out.items.append(item(.line, Self.dataID(route), lines: lines, style(stroke: colors.edge, width: refined ? 7 : 4.2)))
                    segments.append(item(.line, Self.dataID(route), lines: lines, style(stroke: bound.color(a.value), width: refined ? 4 : 2.6)))
                }
                drawn += visible == 0 ? 0 : visible + 1
            }
            out.items += segments
            if !segments.isEmpty { legend?.scale(bound) }

        case .vectorArrows(let vectors, let longest):
            let most = vectors.map(\.magnitude).max() ?? 0
            for v in vectors {
                guard let p = position(v.coordinate) else { continue }
                drawn += 1
                let length = most > 0 ? longest * v.magnitude / most : 0
                out.items.append(item(.point, points: [p], style(fill: color, marker: 1.2)))
                guard length > 0, let d = try Self.heading(v, projection) else { continue }
                out.items.append(Self.arrow(at: p, d.x, d.y, length: length, color: color, width: refined ? 1.8 : 1.3))
                let tip = PlanarPoint(x: p.x + d.x * length, y: p.y + d.y * length)
                out.obstacles.append(PlanarRect(x0: min(p.x, tip.x), y0: min(p.y, tip.y), x1: max(p.x, tip.x), y1: max(p.y, tip.y)))
            }
            if most > 0, drawn > 0 {
                let v = NiceNumbers.floor(most), length = longest * v / most
                legend?.symbols([(v, Self.arrow(at: PlanarPoint(x: 0, y: -4), 1, 0, length: length, color: color, width: refined ? 1.8 : 1.3), length, 8)])
            }

        case .spikes(let sites, let tallest):
            let most = sites.map(\.value).max() ?? 0
            func spike(_ p: PlanarPoint, _ value: Double, _ id: FeatureID?) -> SceneItem {
                let h = most > 0 ? tallest * value / most : 0
                let side = [PlanarPoint(x: p.x - 3, y: p.y), PlanarPoint(x: p.x, y: p.y - h), PlanarPoint(x: p.x + 3, y: p.y)]
                return item(.area, id, area: PlanarGeometry(polygons: h > 0 ? [[side]] : []), lines: [side], style(fill: color, stroke: color, width: 0.9, opacity: 0.8))
            }
            // From north to south, so nearer spikes stand in front.
            let visible = sites.enumerated().compactMap { i, s in position(s.coordinate).map { (i, s, $0) } }.sorted { ($0.2.y, $0.0) < ($1.2.y, $1.0) }
            for (i, s, p) in visible {
                let id = Self.dataID(s.label ?? "site \(i + 1)")
                let mark = spike(p, s.value, id)
                out.items.append(mark)
                out.obstacles.append(PlanarRect(x0: p.x - 3, y0: mark.outline.lines[0][1].y, x1: p.x + 3, y1: p.y))
                if let label = s.label { name(label, id, item(.point, id, points: [p], style(marker: 3))) }
            }
            drawn = visible.count
            if most > 0, drawn > 0 {
                let v = NiceNumbers.floor(most), small = NiceNumbers.floor(v / 4)
                legend?.symbols([small, v].map { ($0, spike(PlanarPoint(x: 3, y: 0), $0, nil), 6, tallest * $0 / most) })
            }

        case .proportionalSymbols(let sites, let largest):
            let most = sites.map(\.value).max() ?? 0
            let look = style(fill: color, stroke: colors.edge, width: refined ? 1.2 : 0.8, opacity: refined ? 0.82 : 0.75)
            // The refined finish keeps the smallest values visible as dots.
            func radius(_ value: Double) -> Double { most > 0 && value > 0 ? max(refined ? 2.4 : 0, largest * (value / most).squareRoot()) : 0 }
            // Large circles first, so small ones stay visible.
            let visible = sites.enumerated().compactMap { i, s in position(s.coordinate).map { (i, s, $0) } }.sorted { ($1.1.value, $0.0) < ($0.1.value, $1.0) }
            for (i, s, p) in visible {
                let id = Self.dataID(s.label ?? "site \(i + 1)")
                var sized = look
                sized.markerSize = radius(s.value)
                let circle = item(.point, id, points: sized.markerSize > 0 ? [p] : [], sized)
                if sized.markerSize > 0 { out.items.append(circle) }
                if let label = s.label { name(label, id, item(.point, id, points: [p], sized)) }
            }
            drawn = visible.count
            if most > 0, drawn > 0 {
                let v = NiceNumbers.floor(most)
                let values = [v, NiceNumbers.floor(v / 4), NiceNumbers.floor(v / 16)].filter { radius($0) >= 1.5 }
                legend?.circles((values.isEmpty ? [v] : values).map { ($0, radius($0)) }, style: look)
            }

        case .distanceRings(let center, let sites, let declared):
            let farthest = sites.map { Self.distance(center.coordinate, $0.coordinate) }.max() ?? 0
            let step = farthest > 0 ? NiceNumbers.step(farthest, count: 4) : 0
            let rings = declared.isEmpty ? NiceNumbers.multiples(of: step, step, min(farthest, DataLayer.maximumDistance)) : declared
            for ring in rings {
                let lines = projection.projected(ProjectableGeometry(try Self.ring(around: center.coordinate, kilometres: ring))).lines
                guard !lines.isEmpty else { continue }
                out.items.append(item(.line, lines: lines, refined ? style(stroke: theme.labels.ink, width: 0.8, opacity: 0.28) : style(stroke: color, width: 0.9, opacity: 0.8)))
                let text = "\(NiceNumbers.text(ring)) km", face = theme.face(.regular), size = refined ? 10.5 : 8.5, m = TextMeasure.of(text, face: face, size: size)
                for bearing in [0.0, 180, 90, 270, 45, 315, 135, 225] {
                    guard let p = position(try Self.destination(center.coordinate, bearing: bearing, kilometres: ring)) else { continue }
                    let box = PlanarRect(x0: p.x - m.width / 2, y0: p.y - (m.ascent + m.descent) / 2, x1: p.x + m.width / 2, y1: p.y + (m.ascent + m.descent) / 2)
                    guard box.x0 >= 1, box.y0 >= 1, box.x1 <= spec.frame.width - 1, box.y1 <= spec.frame.height - 1,
                          !out.obstacles.contains(where: { $0.x0 < box.x1 && box.x0 < $0.x1 && $0.y0 < box.y1 && box.y0 < $0.y1 }) else { continue }
                    out.obstacles.append(box)
                    out.texts.append(PlacedLabel(layer: DataLayer.layerID, feature: nil, text: text, nameKey: "data", position: "ring", x: p.x, y: box.y0 + m.ascent,
                                                 box: box, family: face.family, weight: face.weight, size: size, fill: theme.refinement?.quiet ?? color,
                                                 halo: colors.edge, haloWidth: 2.5, rightToLeft: false))
                    break
                }
            }
            for (i, site) in ([center] + sites).enumerated() {
                guard let p = position(site.coordinate) else { continue }
                drawn += 1
                let id = Self.dataID(site.name)
                let dot = item(.point, id, points: [p], i == 0 ? style(fill: color, stroke: colors.edge, width: refined ? 2 : 1, marker: refined ? 6 : 4.5)
                                                              : style(fill: colors.ink, stroke: colors.edge, width: refined ? 1.2 : 0.8, marker: 3))
                out.items.append(dot)
                name(i == 0 ? site.name : "\(site.name), \(Int(Self.distance(center.coordinate, site.coordinate).rounded())) km", id, dot)
            }
        }
        // A heading alone explains nothing: types without a key, or nothing in view.
        if let legend, !legend.items.isEmpty { out.legend = legend }
        out.receipt = DataReceipt(type: content.type, rows: rows, drawn: drawn, clipped: rows - drawn, missing: missing)
        return out
    }

    /// The legend's title when the author gives none; only where the meaning is fixed by the type.
    static func defaultTitle(_ content: DataLayer.Content) -> String? {
        switch content {
        case .densityContours: "Density, share of peak"
        case .hexbin: "Count"
        default: nil
        }
    }

    // MARK: Geometry on the sphere

    /// Great-circle distance in kilometres on a sphere of the Earth's mean radius.
    static func distance(_ a: GeoCoordinate, _ b: GeoCoordinate) -> Double {
        let p = a.latitude.radians, q = b.latitude.radians
        let u = sin((q - p) / 2), v = sin((b.longitude.radians - a.longitude.radians) / 2)
        let h = min(1, u * u + cos(p) * cos(q) * v * v)
        return 2 * DataLayer.earthRadius * asin(h.squareRoot())
    }

    static func destination(_ from: GeoCoordinate, bearing: Double, kilometres: Double) throws(MapError) -> GeoCoordinate {
        let d = kilometres / DataLayer.earthRadius, b = bearing * .pi / 180, p = from.latitude.radians
        let lat = asin(min(1, max(-1, sin(p) * cos(d) + cos(p) * sin(d) * cos(b))))
        let lon = from.longitude.radians + atan2(sin(b) * sin(d) * cos(p), cos(d) - sin(p) * sin(lat))
        return try coordinate(wrapped(lon * 180 / .pi), min(90, max(-90, lat * 180 / .pi)))
    }

    static func ring(around center: GeoCoordinate, kilometres: Double) throws(MapError) -> GeoGeometry {
        var way: [GeoCoordinate] = []
        for bearing in 0..<180 { way.append(try destination(center, bearing: Double(bearing) * 2, kilometres: kilometres)) }
        way.append(way[0])
        do { return .path(try GeoPath(way, edges: .greatCircle)) } catch { throw .invalid("data: ring of \(kilometres) km: \(error)") }
    }

    static func wrapped(_ longitude: Double) -> Double {
        let v = longitude.truncatingRemainder(dividingBy: 360)
        return v > 180 ? v - 360 : v < -180 ? v + 360 : v
    }

    /// A box of meridians and parallels: parallels as short arcs, a pole as one point.
    static func cell(west: Double, span: Double, south: Double, north: Double) throws(MapError) -> GeoGeometry {
        func parallel(_ latitude: Double) throws(MapError) -> [GeoCoordinate] {
            if abs(latitude) == 90 { return [try coordinate(wrapped(west), latitude)] }
            let n = max(1, Int(span.rounded(.up)))
            return try (0...n).map { (i: Int) throws(MapError) -> GeoCoordinate in try coordinate(wrapped(west + span * Double(i) / Double(n)), latitude) }
        }
        func meridian(_ longitude: Double) throws(MapError) -> [GeoCoordinate] {
            let n = Int(((north - south) / 45).rounded(.up))
            guard n > 1 else { return [] }
            return try (1..<n).map { (i: Int) throws(MapError) -> GeoCoordinate in try coordinate(wrapped(longitude), south + (north - south) * Double(i) / Double(n)) }
        }
        // Half the Earth and more have no single interior a ring could show; split them.
        if span > 90 {
            let parts = Int((span / 90).rounded(.up))
            var cells: [GeoGeometry] = []
            for i in 0..<parts { cells.append(try cell(west: west + span * Double(i) / Double(parts), span: span / Double(parts), south: south, north: north)) }
            return .collection(cells)
        }
        let ring = try parallel(south) + meridian(west + span) + parallel(north).reversed() + meridian(west).reversed()
        do { return .place(Place(try GeoPolygon(shell: try GeoRing.closing(ring, edges: .greatCircle)))) } catch { throw .invalid("data: extent: \(error)") }
    }

    /// The area of declared bounds, also where they touch a pole.
    static func extentPlace(_ b: BoundsSpec) throws(MapError) -> GeoGeometry {
        b.longitudeMode == .allLongitudes || b.longitudeSpan > 90 ? try boundsPlace(b) : try cell(west: b.west, span: b.longitudeSpan, south: b.south, north: b.north)
    }

    static func samples(_ grid: GeoGrid) throws(MapError) -> [GeoCoordinate] {
        let b = grid.bounds
        var out: [GeoCoordinate] = []
        for j in 0..<grid.rows {
            let lat = b.north - (Double(j) + 0.5) * (b.north - b.south) / Double(grid.rows)
            for i in 0..<grid.columns { out.append(try coordinate(wrapped(b.west + (Double(i) + 0.5) * b.longitudeSpan / Double(grid.columns)), lat)) }
        }
        return out
    }

    // MARK: Geometry on the map plane

    /// The position shown at a point of the map plane; nil outside the Earth's outline.
    static func earth(_ projection: Projection, _ x: Double, _ y: Double) -> (longitude: Double, latitude: Double)? {
        guard let g = projection.invert(PlanarPoint(x: x, y: y)), g.longitude.isFinite, g.latitude.isFinite,
              let c = try? GeoCoordinate(longitude: wrapped(g.longitude), latitude: min(90, max(-90, g.latitude))),
              // Inverse formulas also answer beyond the outline; only a true position leads back.
              let back = projection.project(c), hypot(back.x - x, back.y - y) < 1e-4 else { return nil }
        if case .circle(let limit) = projection.clipping {
            let r = Double.pi / 180, lat0 = -projection.rotation.1 * r, lon0 = -projection.rotation.0 * r
            let cosine = sin(lat0) * sin(c.latitude.radians) + cos(lat0) * cos(c.latitude.radians) * cos(c.longitude.radians - lon0)
            guard cosine >= cos(limit * r) else { return nil }
        }
        return (c.longitude.degrees, c.latitude.degrees)
    }

    /// The direction of a vector on the map plane, from a short step along its bearing.
    static func heading(_ v: GeoVector, _ projection: Projection) throws(MapError) -> (x: Double, y: Double)? {
        let kilometres = 0.5
        // A step may cross the map's seam; the step backwards then does not.
        for (bearing, sign) in [(v.direction, 1.0), (v.direction + 180, -1.0)] {
            let end = try destination(v.coordinate, bearing: bearing, kilometres: kilometres)
            guard let a = projection.project(v.coordinate), let b = projection.project(end) else { continue }
            let dx = b.x - a.x, dy = b.y - a.y, d = hypot(dx, dy)
            guard d > 0, d < 50 * projection.scale * kilometres / DataLayer.earthRadius else { continue }
            return (sign * dx / d, sign * dy / d)
        }
        return nil
    }

    static func arrow(at p: PlanarPoint, _ dx: Double, _ dy: Double, length: Double, color: Paint, width: Double) -> SceneItem {
        let head = min(width > 1.5 ? 8 : 7, length * 0.6), neck = length - head
        func at(_ along: Double, _ across: Double) -> PlanarPoint { PlanarPoint(x: p.x + dx * along - dy * across, y: p.y + dy * along + dx * across) }
        return SceneItem(kind: .line, layer: DataLayer.layerID, feature: nil, isFocus: false,
                         area: PlanarGeometry(polygons: [[[at(length, 0), at(neck, head * 0.42), at(neck, -head * 0.42)]]]),
                         outline: PlanarGeometry(lines: [[p, at(neck, 0)]]), points: [],
                         style: ResolvedStyle(fill: color, stroke: color, strokeWidth: width, opacity: 1, markerSize: 0))
    }

    /// Counts points in hexagons with a corner at the top (the binning of d3-hexbin), row by row.
    static func hexagons(_ points: [PlanarPoint], radius: Double) -> [(center: PlanarPoint, count: Int)] {
        struct Cell: Hashable { let row: Int, column: Int }
        let dx = radius * 3.0.squareRoot(), dy = radius * 1.5
        func shift(_ row: Double) -> Double { Int(row) & 1 == 0 ? 0 : 0.5 }
        var counts: [Cell: Int] = [:]
        for p in points {
            let y = p.y / dy
            // The nearest centre lies in one of the two rows around the point.
            var best: (distance: Double, cell: Cell)?
            for row in [y.rounded(.down), y.rounded(.up)] {
                let column = (p.x / dx - shift(row)).rounded()
                let ex = p.x - (column + shift(row)) * dx, ey = p.y - row * dy
                let distance = ex * ex + ey * ey
                if best == nil || distance < best!.distance { best = (distance, Cell(row: Int(row), column: Int(column))) }
            }
            counts[best!.cell, default: 0] += 1
        }
        return counts.sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }.map { cell, count in
            (PlanarPoint(x: (Double(cell.column) + shift(Double(cell.row))) * dx, y: Double(cell.row) * dy), count)
        }
    }

    /// The part of `outline` nearest to each point; throws when two points coincide.
    static func voronoi(_ points: [PlanarPoint], names: [String], within outline: [PlanarPoint]) throws(MapError) -> [[PlanarPoint]] {
        var cells: [[PlanarPoint]] = []
        for (i, p) in points.enumerated() {
            var cell = outline
            func reach() -> Double { cell.map { hypot($0.x - p.x, $0.y - p.y) }.max() ?? 0 }
            var limit = reach()
            let others = points.indices.filter { $0 != i }.map { ($0, hypot(points[$0].x - p.x, points[$0].y - p.y)) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }
            for (j, distance) in others {
                guard distance > 1e-9 else { throw .invalid("data: sites \(names[i]) and \(names[j]) are at the same place on the map") }
                // Farther sites cannot cut the cell any more.
                if distance / 2 > limit { break }
                let q = points[j], mx = (p.x + q.x) / 2, my = (p.y + q.y) / 2, nx = q.x - p.x, ny = q.y - p.y
                func side(_ v: PlanarPoint) -> Double { (v.x - mx) * nx + (v.y - my) * ny }
                var kept: [PlanarPoint] = []
                guard var a = cell.last else { break }
                var sa = side(a)
                for b in cell {
                    let sb = side(b)
                    if (sa <= 0) != (sb <= 0) {
                        let t = sa / (sa - sb)
                        kept.append(PlanarPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                    }
                    if sb <= 0 { kept.append(b) }
                    a = b
                    sa = sb
                }
                if kept.count != cell.count || kept != cell { cell = kept; limit = reach() }
            }
            cells.append(cell)
        }
        return cells
    }
}
