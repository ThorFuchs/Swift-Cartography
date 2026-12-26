// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyNaturalEarth
import CartographyProjection
import Foundation

/// An author-supplied feature: scoped id and explicit geometry. No catalog needed.
public struct AuthorFeature: Sendable {
    public let id: String
    public let geometry: GeoGeometry
    /// Label text for author points; author features are never named from the catalog.
    public let label: String?
    /// An author feature.
    public init(id: String, geometry: GeoGeometry, label: String? = nil) {
        self.id = id
        self.geometry = geometry
        self.label = label
    }
}

/// Resolves a MapSpec: binds subject and layers, chooses and fits the projection,
/// projects and clips every layer, and composes the planar scene.
///
/// The resolver owns geographic validity; the SVG adapter only draws the scene.
public struct MapResolver: Sendable {
    public let catalog: (any FeatureStore)?
    public let catalogID: String?
    public let inputs: [String: [AuthorFeature]]
    /// Colours in place of those of the map's theme; nil keeps the theme. Colours that the map sets win.
    public var colors: MapColors?
    /// How maps are finished.
    public var finish = MapFinish.refined

    /// A resolver over any feature store; `catalogID` is recorded in receipts and the SVG description.
    public init(catalog: (any FeatureStore)? = nil, catalogID: String? = nil, inputs: [String: [AuthorFeature]] = [:]) {
        self.catalog = catalog
        self.catalogID = catalogID
        self.inputs = inputs
    }

    /// A resolver over a Natural Earth pack.
    public init(pack: NaturalEarthPack, inputs: [String: [AuthorFeature]] = [:]) {
        self.init(catalog: pack, catalogID: pack.manifest.id, inputs: inputs)
    }

    /// The theme `spec` names, in ``colors``.
    func themeDefinition(_ spec: MapSpec) throws(MapError) -> ThemeDefinition {
        let theme = try ThemeDefinition.resolve(spec.theme)
        if finish == .refined {
            return theme.refined(by: colors.flatMap { $0.isEmpty ? nil : $0 } ?? .refined, data: spec.data?.content)
        }
        guard let colors, !colors.isEmpty else { return theme }
        return theme.styled(by: colors, showsData: spec.data != nil)
    }

    /// Author geometry must be simple: a self-intersecting or misnested area
    /// would fill unpredictably, so it is rejected rather than drawn. Catalog
    /// geometry is admitted data and is audited by `cartography-pack verify`.
    static func checkedTopology(_ geometry: GeoGeometry, _ what: String) throws(MapError) -> GeoGeometry {
        if let issue = geometry.topologyIssues(limit: 1).first { throw .invalid("\(what): \(issue)") }
        return geometry
    }

    /// Store roles behind the declaration's catalog roles (Natural Earth packs).
    static let storeRoles: [CatalogRole: String] = [
        .countries: "admin0-countries", .populatedPlaces: "populated-places", .land: "land",
        .coastlines: "coastline", .rivers: "rivers-lake-centerlines", .lakes: "lakes",
        .elevationPoints: "elevation-points", .airports: "airports", .ports: "ports",
        .boundaries: "admin0-boundary-lines", .disputedBoundaries: "admin0-disputed-boundary-lines",
    ]

    /// Resolves `spec` into a planar scene with receipts; throws when a required layer or subject cannot be bound.
    public func resolve(_ declared: MapSpec) throws(MapError) -> ResolvedMap {
        if case .twinHemispheres(let meridian) = declared.extent { return try resolveTwin(declared, dividingMeridian: meridian) }
        var spec = declared
        var data: BoundData?, dataFit: GeoGeometry?
        if let layer = declared.data {
            let bound = try bind(layer)
            data = bound
            (spec, dataFit) = try dataView(declared, bound)
        }
        let theme = try themeDefinition(spec)
        var diagnostics: [String] = []

        // 1. Subject.
        let subjectFeatures = try resolveSubject(spec.subject)
        let subjectIDs = Set(subjectFeatures.map(\.id))
        let subjectGeometry: GeoGeometry? = switch spec.subject {
        case .world: nil
        case .features: .collection(subjectFeatures.map(\.geometry.geoGeometry))
        case .bounds(let b): try Self.boundsPlace(b)
        case .geometry(let g): try Self.checkedTopology(g, "subject geometry")
        }

        // 2. Projection: choose, rotate, fit.
        let (chosen, kind, automatic) = try chooseProjection(spec, subject: subjectGeometry)
        let content = PlanarRect(x0: spec.frame.padding, y0: spec.frame.padding,
                                 x1: spec.frame.width - spec.frame.padding, y1: spec.frame.height - spec.frame.padding)
        let fitTarget: ProjectableGeometry
        var window = false
        switch spec.extent {
        case .world, .hemisphere, .twinHemispheres:
            fitTarget = .sphere
        case .fitSubject:
            guard let g = subjectGeometry else { throw .invalid("fitSubject without a subject geometry") }
            fitTarget = ProjectableGeometry(g)
            window = true
        case .bounds(let b):
            fitTarget = ProjectableGeometry(try Self.boundsPlace(b), linearEdges: .asGreatCircle)
            window = true
        case .fitData:
            guard let dataFit else { throw .invalid("fitData needs a data layer") }
            fitTarget = ProjectableGeometry(dataFit)
            window = true
        }
        if case .hemisphere = spec.extent, !["orthographic", "azimuthalEqualArea", "azimuthalEquidistant"].contains(kind) {
            throw .invalid("a hemisphere extent needs an azimuthal projection (orthographic, azimuthalEqualArea or azimuthalEquidistant)")
        }
        // The other azimuthal hemispheres show exactly the half sphere around their centre.
        let base = if case .hemisphere = spec.extent, kind != "orthographic" { chosen.clipped(.circle(degrees: 90)) } else { chosen }
        guard var projection = base.fitted(to: content, fitTarget) else {
            throw .emptyResult("the extent projects to nothing visible")
        }
        if window {
            projection = projection.clipped(to: PlanarRect(width: spec.frame.width, height: spec.frame.height))
        }

        // 3. The page of a map with its own colours, then the decorations below the layers.
        var items: [SceneItem] = []
        if theme.page != .none {
            let (w, h) = (spec.frame.width, spec.frame.height)
            let corners = [PlanarPoint(x: 0, y: 0), PlanarPoint(x: w, y: 0), PlanarPoint(x: w, y: h), PlanarPoint(x: 0, y: h)]
            items.append(SceneItem(kind: .decoration, layer: "decoration:page", feature: nil, isFocus: false,
                                   area: PlanarGeometry(polygons: [[corners]]), outline: PlanarGeometry(), points: [],
                                   style: ResolvedStyle(fill: theme.page, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0)))
        }
        for decoration in spec.decorations {
            switch decoration {
            case .water:
                let sphere = projection.projected(.sphere)
                items.append(SceneItem(kind: .decoration, layer: "decoration:water", feature: nil, isFocus: false,
                                       area: sphere, outline: PlanarGeometry(), points: [],
                                       style: ResolvedStyle(fill: theme.water, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0)))
            case .graticule(let lonStep, let latStep):
                guard lonStep > 0, latStep > 0, lonStep <= 180, latStep <= 90 else { throw .invalid("graticule steps must be in (0, 180] and (0, 90]") }
                let lines = projection.projected(ProjectableGeometry(try Self.graticule(lonStep, latStep)))
                items.append(SceneItem(kind: .decoration, layer: "decoration:graticule", feature: nil, isFocus: false,
                                       area: PlanarGeometry(), outline: lines, points: [], style: theme.graticule))
            case .sphereOutline, .locatorInset, .legend:
                break
            }
        }

        // 4. Layers, bottom to top. Label sources are collected for one global pass.
        let labelling = spec.labels.mode == .on
        var labelSources: [LabelSource] = []
        var receipts: [LayerReceipt] = []
        var legendStyles: [String: ResolvedStyle] = [:]
        // Where the data goes: right above the named layer, else areas above the last area layer
        // (so lines and points stay readable) and symbols above every layer.
        let dataBase = spec.data.flatMap { d in
            spec.layers.lastIndex { d.above == nil ? d.content.isSymbolic || $0.portrayal == .area : $0.id == d.above }
        }
        var dataIndex = items.count
        for (layerIndex, layer) in spec.layers.enumerated() {
            defer { if layerIndex == dataBase { dataIndex = items.count } }
            let labelRole = labelling ? try Self.labelRole(layer, subjectFeatures: subjectFeatures) : nil
            var filterCounts = (rejected: 0, unknown: 0)
            var (features, sourceName, styleBase) = try layerFeatures(layer, theme: theme, subjectFeatures: subjectFeatures,
                                                                      subjectGeometry: subjectGeometry, diagnostics: &diagnostics,
                                                                      filterCounts: &filterCounts)
            guard let features else {
                receipts.append(LayerReceipt(id: layer.id, source: sourceName, selected: 0, drawn: 0, clippedAway: 0, omitted: true,
                                             filteredOut: 0, filterUnknown: 0))
                continue
            }
            if theme.refinement != nil, layer.portrayal == .point, layer.style.markerSize != nil {
                // The ring of a small marker is thinner, or it would be wider than the marker.
                styleBase.strokeWidth = min(styleBase.strokeWidth, styleBase.markerSize * 0.36)
            }
            legendStyles[layer.id] = styleBase
            var drawn = 0, clipped = 0
            var labelSource = labelRole.map { LabelSource(layer: layer, role: $0) }
            let authorLabels: [String?] = if case .input(let id) = layer.source { (inputs[id] ?? []).map(\.label) } else { [] }
            for (index, (fid, geometry, properties)) in features.enumerated() {
                let focus = spec.focus == .highlight && fid.map { subjectIDs.contains($0) } == true
                var style = styleBase
                if layer.style.coloring == .politicalClasses {
                    guard !theme.politicalClasses.isEmpty else { throw .invalid("theme \(spec.theme.id) has no political classes") }
                    if let c = properties?["cartography.paletteClass.MAPCOLOR7"]?.integerValue, (1...7).contains(c) {
                        style.fill = theme.politicalClasses[Int(c) - 1]
                        if Int(c) <= theme.classPatterns.count { style.pattern = theme.classPatterns[Int(c) - 1] }
                    } else {
                        diagnostics.append("\(layer.id): \(fid?.rawValue ?? "feature") has no MAPCOLOR7 class; neutral fill")
                    }
                }
                if focus {
                    style.fill = layer.style.focusFill ?? theme.focusFill
                    if layer.style.focusFill == nil { style.pattern = theme.focusPattern }
                    style.stroke = layer.style.focusStroke ?? theme.focusStroke
                }
                let item = try portray(geometry, as: layer.portrayal, layer: layer.id, feature: fid, focus: focus,
                                       style: style, projection: projection)
                if theme.refinement != nil, let item, item.kind == .line, case .input = layer.source {
                    // An author's line stands off from the map, whatever lies below.
                    var edge = style
                    (edge.stroke, edge.strokeWidth, edge.dash) = (theme.labels.halo, style.strokeWidth + 2.4, [])
                    items.append(SceneItem(kind: .line, layer: layer.id, feature: fid, isFocus: focus, area: PlanarGeometry(), outline: item.outline, points: [], style: edge))
                }
                if let item { items.append(item); drawn += 1 } else { clipped += 1 }
                // Only drawn features are label candidates; a feature outside the view is not a suppression.
                if labelSource != nil, item != nil {
                    let author = index < authorLabels.count ? authorLabels[index] : nil
                    if labelSource!.role == .inputPoint, author == nil { continue }
                    labelSource!.features.append(LabelFeature(id: fid, properties: properties ?? [:], authorText: author,
                                                              item: item, isFocus: focus, order: index))
                }
            }
            if let labelSource { labelSources.append(labelSource) }
            receipts.append(LayerReceipt(id: layer.id, source: sourceName, selected: features.count, drawn: drawn,
                                         clippedAway: clipped, omitted: false,
                                         filteredOut: filterCounts.rejected, filterUnknown: filterCounts.unknown))
        }
        // Highlighted features are drawn last within their layer so neighbours never
        // cover their outline, while layers above (places, rivers) stay above them.
        if spec.focus == .highlight {
            var ordered: [SceneItem] = []
            var start = 0
            while start < items.count {
                var end = start
                while end < items.count, items[end].layer == items[start].layer { end += 1 }
                let run = items[start..<end]
                ordered += run.filter { !$0.isFocus } + run.filter(\.isFocus)
                start = end
            }
            items = ordered
        }

        // 4b. The data layer and its names.
        var drawing: DataDrawing?
        if let data {
            let d = try draw(data, projection: projection, spec: spec, theme: theme)
            items.insert(contentsOf: d.items, at: dataIndex)
            if d.receipt.drawn == 0 { diagnostics.append("data: no row lies in the view") }
            if labelling, !d.labels.isEmpty {
                let layer = try LayerSpec(id: DataLayer.layerID, source: .input(DataLayer.layerID), portrayal: .point)
                labelSources.append(LabelSource(layer: layer, role: .inputPoint, features: d.labels))
            }
            drawing = d
        }

        // 5. Decorations above the layers.
        for decoration in spec.decorations where decoration == .sphereOutline {
            if window {
                diagnostics.append("sphereOutline omitted: the view is a window, the Earth's edge is not visible as a whole")
                continue
            }
            let outline = projection.projected(.sphere)
            items.append(SceneItem(kind: .decoration, layer: "decoration:sphereOutline", feature: nil, isFocus: false,
                                   area: PlanarGeometry(), outline: PlanarGeometry(lines: outline.polygons.flatMap { $0.map { $0 + [$0[0]] } }),
                                   points: [], style: theme.sphereOutline))
        }

        // 5b. Locator insets above the map; their discs keep labels away.
        var insetObstacles: [(FeatureID?, String, PlanarRect)] = []
        for decoration in spec.decorations {
            guard case .locatorInset(let corner, let diameter, let margin) = decoration else { continue }
            guard window else { throw .invalid("a locator inset needs a regional view (bounds or fitSubject extent)") }
            let (insetItems, disc) = try locatorInset(corner: corner, diameter: diameter, margin: margin, main: projection,
                                                      extent: spec.extent, frame: spec.frame, theme: theme)
            items += insetItems
            insetObstacles.append((nil, "label:inset", disc))
        }

        // 5c. Legend above the map and insets; labels keep clear of it.
        var legendLabels: [PlacedLabel] = []
        for decoration in spec.decorations {
            guard case .legend(let corner, let title) = decoration else { continue }
            if spec.decorations.contains(where: { if case .locatorInset(corner, _, _) = $0 { true } else { false } }) {
                throw .invalid("the legend and a locator inset share the \(corner.rawValue) corner")
            }
            var entries: [(String, LayerSpec.Portrayal, ResolvedStyle)] = []
            for (layer, receipt) in zip(spec.layers, receipts) where receipt.drawn > 0 {
                if let text = layer.legendText, let style = legendStyles[layer.id] { entries.append((text, layer.portrayal, style)) }
            }
            guard !entries.isEmpty else {
                diagnostics.append("legend omitted: no drawn layer is listed")
                continue
            }
            let (legendItems, texts, box) = try legend(corner: corner, title: title, entries: entries, frame: spec.frame, theme: theme)
            items += legendItems
            legendLabels += texts
            insetObstacles.append((nil, "label:legend", box))
        }

        // 5d. The data legend, in its corner or the first free one.
        if let drawing, let builder = drawing.legend, case .shown(let wanted, _, _)? = spec.data?.legend {
            let taken = spec.decorations.compactMap { switch $0 { case .legend(let c, _), .locatorInset(let c, _, _): c; default: nil } }
            if let wanted, taken.contains(wanted) { throw .invalid("the data legend shares the \(wanted.rawValue) corner with another legend or inset") }
            guard let corner = wanted ?? [InsetCorner.bottomLeft, .bottomRight, .topLeft, .topRight].first(where: { !taken.contains($0) }) else {
                throw .invalid("no corner is free for the data legend")
            }
            let (legendItems, texts, box) = try builder.placed(in: corner, frame: spec.frame)
            items += legendItems
            legendLabels += texts
            insetObstacles.append((nil, "label:legend", box))
        }
        if let drawing {
            insetObstacles += drawing.obstacles.map { (nil, drawing.texts.isEmpty ? "data:mark" : "label:data", $0) }
            legendLabels = drawing.texts + legendLabels
        }

        // 6. One label pass over every labelled layer, above everything else.
        var placed: [PlacedLabel] = []
        var labelReceipt: LabelReceipt?
        if labelling {
            var overrides: [FeatureID: String] = [:]
            for o in spec.labels.overrides {
                guard let f = try resolveSubject(.features([o.ref])).first else { throw .featureNotFound(o.ref) }
                overrides[f.id] = o.text
            }
            var markers: [(FeatureID?, String, PlanarRect)] = insetObstacles
            for item in items where item.kind == .point {
                let r = item.style.markerSize + item.style.strokeWidth / 2
                for q in item.points { markers.append((item.feature, item.layer, PlanarRect(x0: q.x - r, y0: q.y - r, x1: q.x + r, y1: q.y + r))) }
            }
            let zoom = log2(projection.scale / (content.width / (2 * Double.pi)))
            var placer = LabelPlacer(policy: spec.labels, frame: spec.frame, zoom: (zoom * 1000).rounded() / 1000,
                                     overrides: overrides, projection: projection, paints: theme.labels, refinement: theme.refinement)
            if theme.refinement != nil {
                let own = Set(spec.layers.compactMap { if case .input = $0.source, $0.portrayal == .line { $0.id } else { nil } } + [DataLayer.layerID])
                placer.lines = items.filter { $0.kind == .line && own.contains($0.layer) }.flatMap { Self.steps(along: $0.outline.lines) }
            }
            (placed, labelReceipt) = placer.place(labelSources, obstacles: markers)
            if theme.refinement != nil, let content = spec.data?.content { placed = Self.contrasted(placed, on: items, content: content) }
        }

        let p = projection
        let resolvedProjection = ResolvedProjection(
            kind: kind, rotation: [p.rotation.0, p.rotation.1, p.rotation.2], scale: p.scale,
            translate: [p.translate.x, p.translate.y],
            clipAngle: { if case .circle(let a) = p.clipping { return a } else { return nil } }(),
            clipExtent: p.clipExtent.map { [$0.x0, $0.y0, $0.x1, $0.y1] }, chosenAutomatically: automatic || spec.projection != declared.projection)
        var scene = MapScene(frame: spec.frame, items: items, labels: placed + legendLabels)
        if window, let refinement = theme.refinement { scene.cornerRadius = min(refinement.cornerRadius, min(spec.frame.width, spec.frame.height) / 8) }
        return ResolvedMap(spec: declared, scene: scene, projection: resolvedProjection, panes: [],
                           subjectFeatures: subjectFeatures.map(\.id), layers: receipts, catalogID: catalogID,
                           labels: labelReceipt, data: drawing?.receipt, diagnostics: diagnostics)
    }

    // MARK: Labels

    /// Small boxes along lines, 4 units apart.
    static func steps(along lines: [[PlanarPoint]]) -> [PlanarRect] {
        lines.flatMap { line in
            zip(line, line.dropFirst()).flatMap { a, b in
                let n = max(1, Int((hypot(b.x - a.x, b.y - a.y) / 4).rounded(.up)))
                return (0...min(n, 4000)).map { i in
                    let t = Double(i) / Double(n)
                    return PlanarRect(x0: a.x + (b.x - a.x) * t, y0: a.y + (b.y - a.y) * t, x1: a.x + (b.x - a.x) * t, y1: a.y + (b.y - a.y) * t).inflated(by: 1.5)
                }
            }
        }
    }

    /// A name that lies in one region of a choropleth is white or dark, whichever reads better, without a halo.
    static func contrasted(_ labels: [PlacedLabel], on items: [SceneItem], content: DataLayer.Content) -> [PlacedLabel] {
        switch content {
        case .choropleth, .bivariateChoropleth: break
        default: return labels
        }
        let regions = items.filter { $0.layer == DataLayer.layerID && !$0.area.polygons.isEmpty }
        return labels.map { label in
            let b = label.box, middle = (b.y0 + b.y1) / 2
            let probes = stride(from: 0.0, through: 1, by: 0.125).map { PlanarPoint(x: b.x0 + (b.x1 - b.x0) * $0, y: middle) }
            guard let region = regions.last(where: { r in probes.allSatisfy { r.area.polygonBounds(containing: $0) != nil } }) else { return label }
            let fill = region.style.fill, light = Paint.rgb(0xFF, 0xFF, 0xFF), dark = Paint.rgb(0x1D, 0x1D, 0x1F)
            return label.painted(fill.contrast(with: light) >= 3.2 ? light : dark)
        }
    }

    /// The label class of a layer, or nil when it carries no labels.
    /// `inherit` labels the roles with an admitted label class; `on` elsewhere is an error.
    static func labelRole(_ layer: LayerSpec, subjectFeatures: [CatalogFeature]) throws(MapError) -> LabelRole? {
        let policy = layer.labels
        if policy.mode == .off { return nil }
        let role: LabelRole?
        switch (layer.source, layer.portrayal) {
        case (.catalog(.countries), .area): role = .country
        case (.catalog(.populatedPlaces), .point): role = .place
        case (.catalog(.elevationPoints), .point): role = .peak
        case (.catalog(.airports), .point), (.catalog(.ports), .point):
            role = policy.mode == .on ? .pointOfInterest : nil
        case (.subject, .area): role = subjectFeatures.isEmpty ? nil : .subjectArea
        case (.input, .point): role = .inputPoint
        default: role = nil
        }
        if role == nil, policy.mode == .on {
            throw .unsupported("labels on layer \(layer.id): no admitted label class for this source and portrayal (line and water labels, and areas without a provider anchor, are not admitted)")
        }
        if policy.fields.contains(.elevation), role != .peak {
            throw .invalid("layer \(layer.id): the elevation label field needs elevationPoints")
        }
        if policy.fields.contains(.iata), layer.source != .catalog(.airports) {
            throw .invalid("layer \(layer.id): the iata label field needs airports")
        }
        return role
    }

    // MARK: Subject

    func resolveSubject(_ subject: Subject) throws(MapError) -> [CatalogFeature] {
        guard case .features(let refs) = subject else { return [] }
        var out: [CatalogFeature] = []
        var seen = Set<FeatureID>()
        var countries: [CatalogFeature]?
        for ref in refs {
            guard ref.kind == "admin0" else { throw .unsupported("feature kind \(ref.kind) (admin0 only in SC05)") }
            guard let catalog else { throw .missingCatalog(role: "countries") }
            let feature: CatalogFeature
            do {
                if ref.namespace == .featureID {
                    guard let f = try catalog.feature(FeatureID(ref.value)), f.layer == Self.storeRoles[.countries] else {
                        throw MapError.featureNotFound(ref)
                    }
                    feature = f
                } else {
                    if countries == nil { countries = try catalog.features(in: Self.storeRoles[.countries]!) }
                    let key = switch ref.namespace {
                    case .iso3166Alpha2: "identifiers.iso3166.ISO_A2"
                    case .iso3166Alpha3: "identifiers.iso3166.ISO_A3"
                    default: "identifiers.naturalEarthAdm0A3"
                    }
                    let matches = countries!.filter { $0.properties[key]?.stringValue == ref.value }
                    guard !matches.isEmpty else { throw MapError.featureNotFound(ref) }
                    guard matches.count == 1 else { throw MapError.ambiguousFeature(ref, matches: matches.count) }
                    feature = matches[0]
                }
            } catch let error as MapError {
                throw error
            } catch let error as CatalogError {
                if case .unknownLayer = error { throw MapError.missingCatalog(role: "countries") }
                throw MapError.catalog(error.description)
            } catch {
                throw MapError.catalog("\(error)")
            }
            if seen.insert(feature.id).inserted { out.append(feature) }
        }
        return out
    }

    // MARK: Projection

    func chooseProjection(_ spec: MapSpec, subject: GeoGeometry?) throws(MapError) -> (Projection, String, Bool) {
        func center() -> (Double, Double) {
            switch spec.extent {
            case .bounds(let b): return (b.centerLongitude, (b.south + b.north) / 2)
            case .hemisphere(let c): return (c.longitude.degrees, c.latitude.degrees)
            default: break
            }
            guard let subject, case .region(let w, let e, let s, let n) = subject.sphericalBounds else { return (0, 0) }
            var lon = w + (w <= e ? e - w : e - w + 360) / 2
            if lon > 180 { lon -= 360 }
            return (lon, (s + n) / 2)
        }
        func spans() -> (Double, Double) {
            let (_, s, n, _) = latitudes()
            switch spec.extent {
            case .bounds(let b): return (b.longitudeSpan, n - s)
            default:
                guard let subject, case .region(let w, let e, _, _) = subject.sphericalBounds else { return (360, n - s) }
                return (w <= e ? e - w : e - w + 360, n - s)
            }
        }
        /// (centre latitude, south, north, touches a pole?) of the view.
        func latitudes() -> (Double, Double, Double, Bool) {
            var s = -90.0, n = 90.0
            switch spec.extent {
            case .bounds(let b): s = b.south; n = b.north
            case .hemisphere(let c): s = max(-90, c.latitude.degrees - 90); n = min(90, c.latitude.degrees + 90)
            case .world, .twinHemispheres, .fitData: break
            case .fitSubject:
                if case .region(_, _, let ss, let nn)? = subject?.sphericalBounds { s = ss; n = nn }
            }
            return ((s + n) / 2, s, n, n >= 85 || s <= -85)
        }
        func conic(_ parallels: [Double]?, _ cm: Double?) throws(MapError) -> Projection {
            let (_, s, n, _) = latitudes()
            let ps = parallels ?? [s + (n - s) / 6, n - (n - s) / 6]
            for v in ps { try check(v, -90...90, "standard parallel") }
            let lon = cm ?? center().0
            try check(lon, -180...180, "centralMeridian")
            return Projection.conicEqualArea(parallels: (ps[0], ps[1])).rotated(-lon, 0)
        }
        func azimuthal(_ lon: Double, _ lat: Double) -> Projection {
            // Clip at 170°, not d3's 180° − 1e-3: near the antipode a polygon that encloses it
            // (Antarctica on a north-polar map) fills the disc inverted in d3-geo as well.
            Projection(.azimuthalEqualArea).rotated(-lon, -lat).clipped(.circle(degrees: 170))
        }
        func orthographic(_ lon: Double, _ lat: Double) -> Projection {
            Projection(.orthographic).rotated(-lon, -lat)
        }
        func check(_ v: Double, _ range: ClosedRange<Double>, _ what: String) throws(MapError) {
            guard v.isFinite, range.contains(v) else { throw .invalid("\(what) \(v) outside \(range)") }
        }
        switch spec.projection {
        case .equalEarth(let cm):
            try check(cm, -180...180, "centralMeridian")
            return (Projection(.equalEarth).rotated(-cm, 0), "equalEarth", false)
        case .equirectangular(let cm):
            try check(cm, -180...180, "centralMeridian")
            return (Projection(.equirectangular).rotated(-cm, 0), "equirectangular", false)
        case .orthographic(let c):
            return (orthographic(c.longitude.degrees, c.latitude.degrees), "orthographic", false)
        case .naturalEarth1(let cm):
            try check(cm, -180...180, "centralMeridian")
            return (Projection(.naturalEarth1).rotated(-cm, 0), "naturalEarth1", false)
        case .albers(let parallels, let cm):
            if case .world = spec.extent { throw .invalid("a conic projection cannot show the whole world; use a regional extent") }
            return (try conic(parallels, cm), "albers", false)
        case .azimuthalEqualArea(let c):
            return (azimuthal(c.longitude.degrees, c.latitude.degrees), "azimuthalEqualArea", false)
        case .azimuthalEquidistant(let c):
            // Clipped like the equal-area one; the rim of a full disc is a single point stretched out.
            return (Projection(.azimuthalEquidistant).rotated(-c.longitude.degrees, -c.latitude.degrees).clipped(.circle(degrees: 170)), "azimuthalEquidistant", false)
        case .automatic(.equalArea):
            if case .world = spec.extent { return (Projection(.equalEarth), "equalEarth", true) }
            let (lon, _) = center()
            let (lat, s, n, polar) = latitudes()
            let (dLon, dLat) = spans()
            if polar { return (azimuthal(lon, n >= 85 ? 90 : -90), "azimuthalEqualArea", true) }
            if abs(lat) > 60 { return (azimuthal(lon, lat), "azimuthalEqualArea", true) }
            if dLon > 200 { return (Projection(.equalEarth).rotated(-lon, 0), "equalEarth", true) }
            if abs(lat) >= 15, dLon >= dLat, s * n > 0 { return (try conic(nil, lon), "albers", true) }
            return (azimuthal(lon, lat), "azimuthalEqualArea", true)
        case .automatic(.globe):
            let (lon, lat) = center()
            return (orthographic(lon, lat), "orthographic", true)
        case .automatic(.reference):
            if case .world = spec.extent { return (Projection(.equalEarth), "equalEarth", true) }
            if case .hemisphere(let c) = spec.extent { return (orthographic(c.longitude.degrees, c.latitude.degrees), "orthographic", true) }
            let (lon, lat) = center()
            let (dLon, dLat) = spans()
            if dLon <= 120, dLat <= 90 { return (orthographic(lon, lat), "orthographic", true) }
            return (Projection(.equalEarth).rotated(-lon, 0), "equalEarth", true)
        }
    }

    // MARK: Insets

    /// A locator globe: water disc, land, the main view's outline and the globe edge.
    /// The legend panel: a box in `corner`, a swatch per entry drawn with the
    /// layer's own style, and the texts as placed labels (Fira Sans metrics).
    func legend(corner: InsetCorner, title: String?, entries: [(String, LayerSpec.Portrayal, ResolvedStyle)],
                frame: MapFrame, theme: ThemeDefinition) throws(MapError) -> ([SceneItem], [PlacedLabel], PlanarRect) {
        let refined = theme.refinement != nil, regular = theme.face(.regular), semibold = theme.face(.semibold)
        let margin = refined ? 12.0 : 10, pad = refined ? 10.0 : 6, gap = refined ? 8.0 : 6, rowGap = refined ? 5.0 : 4
        let swatchWidth = refined ? 14.0 : 16, swatchHeight = refined ? 14.0 : 10
        let textSize = refined ? 11.0 : 9, titleSize = refined ? 11.0 : 10
        let measures = entries.map { TextMeasure.of($0.0, face: regular, size: textSize) }
        let titleMeasure = title.map { TextMeasure.of($0, face: semibold, size: titleSize) }
        let rowHeight = max(swatchHeight, measures.map { $0.ascent + $0.descent }.max() ?? 0)
        let titleHeight = titleMeasure.map { $0.ascent + $0.descent + rowGap } ?? 0
        let width = 2 * pad + max(swatchWidth + gap + (measures.map(\.width).max() ?? 0), titleMeasure?.width ?? 0)
        let height = 2 * pad + titleHeight + Double(entries.count) * rowHeight + Double(entries.count - 1) * rowGap
        guard width <= frame.width / 2, height <= frame.height - 2 * margin else {
            throw .invalid("the legend (\(Int(width.rounded(.up))) × \(Int(height.rounded(.up)))) does not fit the frame: at most half its width and its height less margins")
        }
        let x0 = corner == .topLeft || corner == .bottomLeft ? margin : frame.width - margin - width
        let y0 = corner == .topLeft || corner == .topRight ? margin : frame.height - margin - height
        let box = PlanarRect(x0: x0, y0: y0, x1: x0 + width, y1: y0 + height)
        func rect(_ r: PlanarRect) -> [PlanarPoint] {
            [PlanarPoint(x: r.x0, y: r.y0), PlanarPoint(x: r.x1, y: r.y0), PlanarPoint(x: r.x1, y: r.y1), PlanarPoint(x: r.x0, y: r.y1), PlanarPoint(x: r.x0, y: r.y0)]
        }
        func decoration(_ area: PlanarGeometry, _ outline: PlanarGeometry, _ points: [PlanarPoint], _ style: ResolvedStyle) -> SceneItem {
            SceneItem(kind: .decoration, layer: "decoration:legend", feature: nil, isFocus: false, area: area, outline: outline, points: points, style: style)
        }
        let panel = refined ? box.roundedRing(10) : rect(box)
        var items = [decoration(PlanarGeometry(polygons: [[panel]]), PlanarGeometry(lines: [rect(box)]), [], theme.legendPanel)]
        var labels: [PlacedLabel] = []
        func text(_ t: String, _ m: TextMeasure, face: LabelFontFace, size: Double, left: Double, top: Double) {
            let b = PlanarRect(x0: left, y0: top, x1: left + m.width, y1: top + m.ascent + m.descent)
            labels.append(PlacedLabel(layer: "legend", feature: nil, text: t, nameKey: "legend", position: "legend",
                                      x: (b.x0 + b.x1) / 2, y: b.y0 + m.ascent, box: b, family: face.family, weight: face.weight,
                                      size: size, fill: theme.legendText, halo: .none, haloWidth: 0, rightToLeft: m.rightToLeft))
        }
        var y = y0 + pad
        if let title, let titleMeasure {
            text(title, titleMeasure, face: semibold, size: titleSize, left: x0 + pad, top: y)
            y += titleHeight
        }
        for ((label, portrayal, style), m) in zip(entries, measures) {
            let mid = y + rowHeight / 2
            let swatch = PlanarRect(x0: x0 + pad, y0: mid - swatchHeight / 2, x1: x0 + pad + swatchWidth, y1: mid + swatchHeight / 2)
            switch portrayal {
            case .area:
                let ring = refined ? swatch.roundedRing(4) : rect(swatch)
                items.append(decoration(PlanarGeometry(polygons: [[ring]]), PlanarGeometry(lines: [refined ? ring + [ring[0]] : ring]), [], style))
            case .line:
                items.append(decoration(PlanarGeometry(), PlanarGeometry(lines: [[PlanarPoint(x: swatch.x0, y: mid), PlanarPoint(x: swatch.x1, y: mid)]]), [], style))
            case .point:
                items.append(decoration(PlanarGeometry(), PlanarGeometry(), [PlanarPoint(x: (swatch.x0 + swatch.x1) / 2, y: mid)], style))
            }
            text(label, m, face: regular, size: textSize, left: swatch.x1 + gap, top: mid - (m.ascent + m.descent) / 2)
            y += rowHeight + rowGap
        }
        return (items, labels, box)
    }

    func locatorInset(corner: InsetCorner, diameter: Double, margin: Double, main: Projection, extent: Extent,
                      frame: MapFrame, theme: ThemeDefinition) throws(MapError) -> ([SceneItem], PlanarRect) {
        guard diameter.isFinite, margin.isFinite, diameter >= 40, margin >= 0,
              diameter + 2 * margin <= min(frame.width, frame.height) / 2 else {
            throw .invalid("locator inset diameter \(diameter) and margin \(margin) must fit within half the frame (diameter ≥ 40)")
        }
        let x0 = corner == .topLeft || corner == .bottomLeft ? margin : frame.width - margin - diameter
        let y0 = corner == .topLeft || corner == .topRight ? margin : frame.height - margin - diameter
        let disc = PlanarRect(x0: x0, y0: y0, x1: x0 + diameter, y1: y0 + diameter)

        // The view's outline on the sphere: the bounds as declared, else the frame inverted.
        let viewOutline: GeoGeometry
        let centre: (Double, Double)
        if case .bounds(let b) = extent {
            viewOutline = Self.outline(try Self.boundsPlace(b))
            centre = (b.centerLongitude, (b.south + b.north) / 2)
        } else {
            var coords: [GeoCoordinate] = []
            let w = frame.width, h = frame.height, n = 48
            var edge: [PlanarPoint] = []
            for i in 0..<n { edge.append(PlanarPoint(x: w * Double(i) / Double(n), y: 0)) }
            for i in 0..<n { edge.append(PlanarPoint(x: w, y: h * Double(i) / Double(n))) }
            for i in 0..<n { edge.append(PlanarPoint(x: w - w * Double(i) / Double(n), y: h)) }
            for i in 0..<n { edge.append(PlanarPoint(x: 0, y: h - h * Double(i) / Double(n))) }
            edge.append(edge[0])
            do throws(GeoError) {
                for q in edge {
                    guard let g = main.invert(q) else { throw .nonFinite(.latitude) }
                    var lon = g.longitude.truncatingRemainder(dividingBy: 360)
                    if lon > 180 { lon -= 360 } else if lon < -180 { lon += 360 }
                    coords.append(try GeoCoordinate(longitude: lon, latitude: g.latitude))
                }
                viewOutline = .path(try GeoPath(coords, edges: .greatCircle))
            } catch {
                throw .invalid("locator inset: the frame edge does not invert to the sphere (the view is not regional)")
            }
            guard let c = main.invert(PlanarPoint(x: w / 2, y: h / 2)) else { throw .invalid("locator inset: no view centre") }
            centre = (c.longitude, c.latitude)
        }
        let content = disc.inflated(by: -1)
        guard let globe = Projection(.orthographic).rotated(-centre.0, -centre.1).fitted(to: content, .sphere) else {
            throw .emptyResult("locator inset projects to nothing")
        }
        let sphere = globe.projected(.sphere)
        let themeLand = theme.roles[.land]?.fill ?? .none
        let landPaint: Paint = themeLand == .none ? .rgb(0xF3, 0xF0, 0xE8) : themeLand
        let landStyle = ResolvedStyle(fill: landPaint, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0)
        var items: [SceneItem] = []
        // A white ring separates the globe from the map beneath.
        items.append(SceneItem(kind: .decoration, layer: "inset:locator:halo", feature: nil, isFocus: false,
                               area: PlanarGeometry(), outline: PlanarGeometry(lines: sphere.polygons.flatMap { $0.map { $0 + [$0[0]] } }),
                               points: [], style: ResolvedStyle(fill: .none, stroke: theme.labels.halo, strokeWidth: 3, opacity: 1, markerSize: 0)))
        items.append(SceneItem(kind: .decoration, layer: "inset:locator:water", feature: nil, isFocus: false,
                               area: sphere, outline: PlanarGeometry(), points: [],
                               style: ResolvedStyle(fill: theme.water, stroke: .none, strokeWidth: 0, opacity: 1, markerSize: 0)))
        // Land from the land role, else from the countries (a partial catalog may lack visible land).
        for role in ["land", "admin0-countries"] {
            guard let catalog, catalog.layerRoles.contains(role) else { continue }
            let features: [CatalogFeature]
            do throws(CatalogError) { features = try catalog.features(in: role) } catch { throw .catalog(error.description) }
            var land = PlanarGeometry()
            for f in features { land.polygons += globe.projected(ProjectableGeometry(f.geometry.geoGeometry)).polygons }
            // Generalise to the inset's size: a quarter output unit is invisible at this scale.
            land = land.simplified(tolerance: 0.25)
            guard !land.polygons.isEmpty else { continue }
            items.append(SceneItem(kind: .decoration, layer: "inset:locator:land", feature: nil, isFocus: false,
                                   area: land, outline: PlanarGeometry(), points: [], style: landStyle))
            break
        }
        let outline = globe.projected(ProjectableGeometry(viewOutline))
        let pts = outline.lines.flatMap { $0 }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let focus = theme.refinement?.insetMark ?? (theme.focusStroke == .none ? Paint.rgb(0xC0, 0x39, 0x2B) : theme.focusStroke)
        if let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max(), max(maxX - minX, maxY - minY) >= 4 {
            items.append(SceneItem(kind: .decoration, layer: "inset:locator:extent", feature: nil, isFocus: false,
                                   area: PlanarGeometry(), outline: outline, points: [],
                                   style: ResolvedStyle(fill: .none, stroke: focus, strokeWidth: 1.5, opacity: 1, markerSize: 0)))
        } else if let p = globe.project(try Self.coordinate(centre.0, centre.1)) {
            // The view is too small to outline at this size: mark its centre.
            items.append(SceneItem(kind: .point, layer: "inset:locator:extent", feature: nil, isFocus: false,
                                   area: PlanarGeometry(), outline: PlanarGeometry(), points: [p],
                                   style: ResolvedStyle(fill: focus, stroke: theme.labels.halo, strokeWidth: 1, opacity: 1, markerSize: 3)))
        }
        items.append(SceneItem(kind: .decoration, layer: "inset:locator:outline", feature: nil, isFocus: false,
                               area: PlanarGeometry(), outline: PlanarGeometry(lines: sphere.polygons.flatMap { $0.map { $0 + [$0[0]] } }),
                               points: [], style: theme.sphereOutline))
        return (items, disc.inflated(by: 2))
    }

    static func coordinate(_ lon: Double, _ lat: Double) throws(MapError) -> GeoCoordinate {
        do throws(GeoError) { return try GeoCoordinate(longitude: lon, latitude: lat) } catch { throw .invalid("coordinate: \(error)") }
    }

    // MARK: Layers

    typealias Selected = [(FeatureID?, GeoGeometry, [String: PropertyValue]?)]

    func layerFeatures(_ layer: LayerSpec, theme: ThemeDefinition, subjectFeatures: [CatalogFeature],
                       subjectGeometry: GeoGeometry?, diagnostics: inout [String],
                       filterCounts: inout (rejected: Int, unknown: Int)) throws(MapError) -> (Selected?, String, ResolvedStyle) {
        switch layer.source {
        case .subject:
            let base = theme.subject.overridden(by: layer.style)
            if !subjectFeatures.isEmpty {
                return (subjectFeatures.map { ($0.id, $0.geometry.geoGeometry, $0.properties) }, "subject", base)
            }
            guard let g = subjectGeometry else { throw .invalid("layer \(layer.id): the subject has no geometry") }
            return ([(nil, g, nil)], "subject", base)
        case .input(let id):
            guard let features = inputs[id] else {
                if layer.requirement == .optional {
                    diagnostics.append("layer \(layer.id): input \(id) not bound; optional layer omitted")
                    return (nil, "input:\(id)", theme.subject)
                }
                throw .invalid("layer \(layer.id): input \(id) is not bound")
            }
            let base = (theme.input[layer.portrayal] ?? theme.subject).overridden(by: layer.style)
            for feature in features { _ = try Self.checkedTopology(feature.geometry, "input \(id) feature \(feature.id)") }
            return (features.map { (FeatureID("input/\(id):\($0.id)"), $0.geometry, nil) }, "input:\(id)", base)
        case .catalog(let role):
            let base = theme.roles[role]!.overridden(by: layer.style)
            let storeRole = Self.storeRoles[role]!
            guard let catalog, catalog.layerRoles.contains(storeRole) else {
                if layer.requirement == .optional {
                    diagnostics.append("layer \(layer.id): role \(role.rawValue) not in the catalog; optional layer omitted")
                    return (nil, "catalog:\(role.rawValue)", base)
                }
                throw .missingCatalog(role: role.rawValue)
            }
            var features: [CatalogFeature]
            if layer.selection == .subjectOnly {
                features = subjectFeatures.filter { $0.layer == storeRole }
            } else {
                do throws(CatalogError) {
                    features = try catalog.features(in: storeRole)
                } catch {
                    throw .catalog(error.description)
                }
            }
            if layer.selection == .subjectOnly, features.isEmpty {
                throw .emptyResult("layer \(layer.id): no subject feature belongs to role \(role.rawValue)")
            }
            if let filter = layer.filter {
                let bound = try BoundFilter(filter, role: role, resolve: { (ref: FeatureRef) throws(MapError) -> CatalogFeature in
                    guard let f = try resolveSubject(.features([ref])).first else { throw .featureNotFound(ref) }
                    return f
                }, countries: { () throws(MapError) -> [CatalogFeature] in
                    do { return try catalog.features(in: Self.storeRoles[.countries]!) } catch { throw .missingCatalog(role: "countries") }
                })
                var kept: [CatalogFeature] = []
                for f in features {
                    switch bound.evaluate(f) {
                    case .yes: kept.append(f)
                    case .no: filterCounts.rejected += 1
                    case .unknown: filterCounts.unknown += 1
                    }
                }
                if filterCounts.unknown > 0 {
                    diagnostics.append("layer \(layer.id): \(filterCounts.unknown) features excluded because the filter could not decide them (missing field)")
                }
                features = kept
            }
            return (features.map { ($0.id, $0.geometry.geoGeometry, $0.properties) }, "catalog:\(role.rawValue)", base)
        }
    }

    func portray(_ geometry: GeoGeometry, as portrayal: LayerSpec.Portrayal, layer: String, feature: FeatureID?,
                 focus: Bool, style: ResolvedStyle, projection: Projection) throws(MapError) -> SceneItem? {
        switch portrayal {
        case .area:
            guard Self.isAreal(geometry) else { throw .invalid("layer \(layer): area portrayal needs areal geometry (\(feature?.rawValue ?? "input"))") }
            let fill = projection.projected(ProjectableGeometry(geometry))
            guard !fill.polygons.isEmpty else { return nil }
            let outline = style.stroke == .none ? PlanarGeometry() : projection.projected(ProjectableGeometry(Self.outline(geometry)))
            return SceneItem(kind: .area, layer: layer, feature: feature, isFocus: focus, area: fill, outline: outline, points: [], style: style)
        case .line:
            let lines = projection.projected(ProjectableGeometry(Self.isAreal(geometry) ? Self.outline(geometry) : geometry))
            guard !lines.lines.isEmpty else { return nil }
            guard lines.points.isEmpty else { throw .invalid("layer \(layer): line portrayal of point geometry") }
            return SceneItem(kind: .line, layer: layer, feature: feature, isFocus: focus, area: PlanarGeometry(), outline: lines, points: [], style: style)
        case .point:
            guard Self.isPunctual(geometry) else { throw .invalid("layer \(layer): point portrayal needs point geometry") }
            let projected = projection.projected(ProjectableGeometry(geometry))
            guard !projected.points.isEmpty else { return nil }
            return SceneItem(kind: .point, layer: layer, feature: feature, isFocus: focus, area: PlanarGeometry(), outline: PlanarGeometry(), points: projected.points, style: style)
        }
    }

    // MARK: Geometry helpers

    static func isAreal(_ g: GeoGeometry) -> Bool {
        switch g {
        case .place: true
        case .collection(let m): !m.isEmpty && m.allSatisfy(isAreal)
        default: false
        }
    }

    static func isPunctual(_ g: GeoGeometry) -> Bool {
        switch g {
        case .point, .multiPoint: true
        case .collection(let m): !m.isEmpty && m.allSatisfy(isPunctual)
        default: false
        }
    }

    /// Every ring of an areal geometry as open paths, for stroking without cut edges.
    ///
    /// Source data cut at the antimeridian or closed along a pole (Russia,
    /// Fiji, Antarctica) has ring edges that run along ±180° or along a pole.
    /// Those edges bound the data, not the feature, so the ring is split there
    /// and they are never stroked, wherever the map's own seam lies.
    static func outline(_ g: GeoGeometry) -> GeoGeometry {
        switch g {
        case .place(let place):
            var paths: [GeoPath] = []
            for polygon in place.polygons {
                for ring in polygon.rings {
                    var run: [GeoCoordinate] = []
                    func flush() {
                        if run.count >= 2, let path = try? GeoPath(run, edges: ring.edges) { paths.append(path) }
                        run = []
                    }
                    for (i, v) in ring.vertices.enumerated() {
                        if i > 0, ring.edges == .coordinateLinear, isSourceCut(ring.vertices[i - 1], v) {
                            flush()
                        }
                        run.append(v)
                    }
                    flush()
                }
            }
            return .multiPath(paths)
        case .collection(let m): return .collection(m.map(outline))
        default: return g
        }
    }

    /// A coordinate-linear edge along the antimeridian (both ends on the same ±180°) or along a pole.
    static func isSourceCut(_ a: GeoCoordinate, _ b: GeoCoordinate) -> Bool {
        let la = a.longitude.degrees, lb = b.longitude.degrees
        if abs(la) == 180, la == lb { return true }
        return a.isPole && a.latitude == b.latitude
    }

    /// The bounds as a place (ring sampled every half degree; edges as short great-circle arcs).
    static func boundsPlace(_ b: BoundsSpec) throws(MapError) -> GeoGeometry {
        if b.longitudeMode == .allLongitudes, b.south == -90, b.north == 90 { return .place(.earth) }
        if b.longitudeMode == .allLongitudes, b.north == 90 || b.south == -90 {
            // A polar cap: one ring along the other parallel, interior to the left
            // (eastward for a northern cap, westward for a southern one).
            let north = b.north == 90
            let lat = north ? b.south : b.north
            do throws(GeoError) {
                let lons = stride(from: -180.0, to: 180.0, by: 0.5).map { north ? $0 : -$0 }
                let coords = try lons.map { (lon: Double) throws(GeoError) -> GeoCoordinate in try GeoCoordinate(longitude: lon, latitude: lat) }
                return .place(Place(try GeoPolygon(shell: try GeoRing.closing(coords, edges: .greatCircle))))
            } catch {
                throw .invalid("bounds do not form a valid polar cap: \(error)")
            }
        }
        let span = b.longitudeSpan
        let nLon = max(2, Int((span / 0.5).rounded(.up))), nLat = max(2, Int(((b.north - b.south) / 0.5).rounded(.up)))
        func wrap(_ lon: Double) -> Double { lon > 180 ? lon - 360 : lon }
        // A pole is one point, not a parallel: it takes the place of the whole edge.
        let southPole = b.south == -90, northPole = b.north == 90
        var ring: [(Double, Double)] = []
        for i in 0..<(southPole ? 1 : nLon) { ring.append((wrap(b.west + span * Double(i) / Double(nLon)), b.south)) }
        for i in (southPole ? 1 : 0)..<nLat { ring.append((wrap(b.west + span), b.south + (b.north - b.south) * Double(i) / Double(nLat))) }
        for i in 0..<(northPole ? 1 : nLon) { ring.append((wrap(b.west + span - span * Double(i) / Double(nLon)), b.north)) }
        for i in (northPole ? 1 : 0)..<nLat { ring.append((b.west, b.north - (b.north - b.south) * Double(i) / Double(nLat))) }
        do throws(GeoError) {
            let coords = try ring.map { (p: (Double, Double)) throws(GeoError) -> GeoCoordinate in try GeoCoordinate(longitude: p.0, latitude: p.1) }
            let shell = try GeoRing.closing(coords, edges: .greatCircle)
            return .place(Place(try GeoPolygon(shell: shell)))
        } catch {
            throw .invalid("bounds do not form a valid region: \(error)")
        }
    }

    /// Meridians every `lonStep` (from 89° S to 89° N, so they do not converge into a blot at the poles) and parallels every `latStep`.
    static func graticule(_ lonStep: Double, _ latStep: Double) throws(MapError) -> GeoGeometry {
        var paths: [GeoPath] = []
        do throws(GeoError) {
            var lon = -180.0
            while lon < 180 {
                let vs = try stride(from: -89.0, through: 89.0, by: 1).map { (lat: Double) throws(GeoError) -> GeoCoordinate in try GeoCoordinate(longitude: lon, latitude: lat) }
                paths.append(try GeoPath(vs, edges: .coordinateLinear))
                lon += lonStep
            }
            var lat = -90.0 + latStep
            while lat < 90 {
                let vs = try stride(from: -180.0, through: 180.0, by: 1).map { (l: Double) throws(GeoError) -> GeoCoordinate in try GeoCoordinate(longitude: l, latitude: lat) }
                paths.append(try GeoPath(vs, edges: .coordinateLinear))
                lat += latStep
            }
        } catch {
            throw .invalid("graticule: \(error)")
        }
        return .multiPath(paths)
    }
}

extension ResolvedStyle {
    func overridden(by s: LayerStyle) -> ResolvedStyle {
        ResolvedStyle(fill: s.fill ?? fill, stroke: s.stroke ?? stroke, strokeWidth: s.strokeWidth ?? strokeWidth,
                      opacity: s.opacity ?? opacity, markerSize: s.markerSize ?? markerSize, dash: dash, pattern: s.fill == nil ? pattern : nil)
    }
}

