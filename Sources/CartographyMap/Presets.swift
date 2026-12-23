// SPDX-License-Identifier: Apache-2.0
import CartographyCore

/// Exact, versioned preset expansion (declarations.md §3.1).
///
/// A present top-level field replaces the preset's value atomically; lists are
/// complete replacements; omission keeps the preset value. Unknown preset ids
/// or versions are errors, never "latest".
public enum Presets {
    /// Preset ids admitted so far, all at version 1 (S12 since SC06; S03, S04, S08 and S19 since 0.4.0).
    public static let admitted = ["S01", "S02", "S03", "S04", "S07", "S08", "S09", "S11", "S12", "S19"]

    /// Expands a request into a complete specification; throws on unknown presets or invalid combinations.
    public static func expand(_ request: MapRequest) throws(MapError) -> MapSpec {
        guard request.schemaVersion == 1 else { throw .unsupported("schemaVersion \(request.schemaVersion)") }
        let base = try defaults(for: request.preset, subject: request.subject, data: request.data)
        let subject = request.subject ?? base.subject
        let extent = request.extent ?? base.extent
        let layers = request.layers ?? base.layers
        if base.requiresFeatureSubject {
            guard case .features(let refs)? = request.subject, !refs.isEmpty else {
                throw .invalid("preset \(request.preset!.id) needs a features subject (a country reference)")
            }
        }
        if request.preset?.id == "S11" {
            guard request.extent != nil, request.layers != nil else { throw .invalid("preset S11 needs an explicit extent and layers") }
        }
        if request.preset?.id == "S19" {
            switch request.extent {
            case .hemisphere?, .twinHemispheres?: break
            default: throw .invalid("preset S19 needs a hemisphere or twinHemispheres extent")
            }
        }
        guard let resolvedSubject = subject else { throw .invalid("no subject; give one or choose a preset") }
        guard let resolvedExtent = extent else { throw .invalid("no extent; give one or choose a preset") }
        guard let resolvedLayers = layers else { throw .invalid("no layers; give a list (possibly empty) or choose a preset") }
        var ids = Set<String>()
        for layer in resolvedLayers where !ids.insert(layer.id).inserted { throw .invalid("layer id \(layer.id) repeated") }
        if let data = request.data {
            if case .twinHemispheres = resolvedExtent { throw .unsupported("a data layer on twin hemispheres; use a world, hemisphere, bounds or fitData extent") }
            guard !ids.contains(DataLayer.layerID) else { throw .invalid("layer id \(DataLayer.layerID) belongs to the data layer") }
            if let above = data.above, !ids.contains(above) { throw .invalid("data: there is no layer \(above) to draw above") }
        } else if case .fitData = resolvedExtent {
            throw .invalid("fitData needs a data layer")
        }
        if case .fitSubject = resolvedExtent, case .world = resolvedSubject {
            throw .invalid("fitSubject needs a subject other than the world; use extent world")
        }
        return MapSpec(
            schemaVersion: 1, preset: request.preset, subject: resolvedSubject, extent: resolvedExtent,
            focus: request.focus ?? base.focus, projection: request.projection ?? base.projection,
            layers: resolvedLayers, frame: request.frame, theme: request.theme ?? base.theme,
            labels: request.labels ?? base.labels, decorations: request.decorations ?? base.decorations, data: request.data)
    }

    struct Defaults {
        var subject: Subject?
        var extent: Extent?
        var focus: FocusMode = .none
        var projection: ProjectionRequest = .automatic(goal: .reference)
        var layers: [LayerSpec]?
        var theme: ThemeRef = .reference
        var decorations: [Decoration] = []
        var labels: LabelPolicy = .off
        var requiresFeatureSubject = false
    }

    static func defaults(for preset: PresetRef?, subject: Subject? = nil, data: DataLayer? = nil) throws(MapError) -> Defaults {
        guard let preset else {
            var d = Defaults()
            // Data without a preset: an area-true reference map around it, its names switched on.
            if data != nil {
                d.subject = .world
                d.extent = .fitData
                d.projection = .automatic(goal: .equalArea)
                d.layers = [try LayerSpec(id: "land", source: .catalog(.land), portrayal: .area),
                            try LayerSpec(id: "coastlines", source: .catalog(.coastlines), portrayal: .line),
                            try LayerSpec(id: "boundaries", source: .catalog(.boundaries), requirement: .optional, portrayal: .line)]
                d.decorations = [.water]
                d.labels = try LabelPolicy()
            }
            return d
        }
        guard preset.version == 1, admitted.contains(preset.id) else {
            throw .unsupported("preset \(preset.id) version \(preset.version) (admitted: \(admitted.joined(separator: ", ")) at version 1)")
        }
        func layer(_ id: String, _ role: CatalogRole, _ portrayal: LayerSpec.Portrayal,
                   selection: LayerSpec.Selection = .all, style: LayerStyle = .inherit) -> LayerSpec {
            // Preset layers are valid by construction.
            try! LayerSpec(id: id, source: .catalog(role), selection: selection, portrayal: portrayal, style: style)
        }
        var d = Defaults()
        switch preset.id {
        case "S01":   // World outline
            d.subject = .world
            d.extent = .world
            d.layers = [layer("land", .land, .area), layer("coastlines", .coastlines, .line)]
            d.decorations = [.water, .graticule(longitudeStep: 30, latitudeStep: 30), .sphereOutline]
        case "S02":   // Political world
            d.subject = .world
            d.extent = .world
            d.theme = .politicalAtlas
            d.layers = [layer("countries", .countries, .area, style: LayerStyle(coloring: .politicalClasses)),
                        layer("lakes", .lakes, .area)]
            d.decorations = [.water, .graticule(longitudeStep: 30, latitudeStep: 30), .sphereOutline]
        case "S03", "S04":   // World capitals; world cities by rank
            d.subject = .world
            d.extent = .world
            let filter: LayerFilter = preset.id == "S03" ? .capitalStatus([.national]) : .rank(maxRank: 2)
            d.layers = [try! LayerSpec(id: "land", source: .catalog(.land), portrayal: .area, legend: .hidden),
                        layer("countries", .countries, .area),
                        try! LayerSpec(id: preset.id == "S03" ? "capitals" : "cities", source: .catalog(.populatedPlaces),
                                       portrayal: .point, filter: filter,
                                       legend: .label(preset.id == "S03" ? "National capital" : "City"))]
            d.decorations = [.water, .graticule(longitudeStep: 30, latitudeStep: 30), .sphereOutline]
        case "S08":   // Country gazetteer: the country, its neighbours and its populated places
            d.extent = .fitSubject
            d.focus = .highlight
            d.requiresFeatureSubject = true
            if case .features(let refs)? = subject, !refs.isEmpty {
                let within = refs.map { LayerFilter.adminWithin($0) }
                d.layers = [layer("countries", .countries, .area),
                            try LayerSpec(id: "places", source: .catalog(.populatedPlaces), portrayal: .point,
                                          filter: within.count == 1 ? within[0] : .or(within))]
            }
            d.decorations = [.water]
        case "S19":   // Hemisphere (one, or the world as two)
            d.subject = .world
            d.projection = .automatic(goal: .globe)
            d.layers = [layer("land", .land, .area), layer("countries", .countries, .area), layer("lakes", .lakes, .area),
                        layer("coastlines", .coastlines, .line)]
            d.decorations = [.water, .graticule(longitudeStep: 30, latitudeStep: 30), .sphereOutline]
        case "S07":   // Country outline
            d.extent = .fitSubject
            d.focus = .isolate
            d.layers = [layer("country", .countries, .area, selection: .subjectOnly)]
            d.requiresFeatureSubject = true
        case "S09":   // Country locator
            d.extent = .world
            d.focus = .highlight
            d.projection = .automatic(goal: .globe)
            d.layers = [layer("countries", .countries, .area)]
            d.decorations = [.water, .graticule(longitudeStep: 30, latitudeStep: 30), .sphereOutline]
            d.requiresFeatureSubject = true
        case "S12":   // Physical reference: land, water, rivers, peaks with elevation
            d.subject = .world
            d.extent = .world
            let peakLabels = try! LayerLabelPolicy(mode: .inherit, fields: [.name, .elevation])
            d.layers = [layer("land", .land, .area), layer("lakes", .lakes, .area), layer("rivers", .rivers, .line),
                        layer("coastlines", .coastlines, .line),
                        try! LayerSpec(id: "peaks", source: .catalog(.elevationPoints), portrayal: .point, labels: peakLabels)]
            d.decorations = [.water, .graticule(longitudeStep: 30, latitudeStep: 30)]
        default:      // S11 arbitrary window: everything explicit
            d.subject = .world
        }
        return d
    }
}
