// SPDX-License-Identifier: Apache-2.0
import CartographyCore

/// Exact, versioned preset expansion (declarations.md §3.1).
///
/// A present top-level field replaces the preset's value atomically; lists are
/// complete replacements; omission keeps the preset value. Unknown preset ids
/// or versions are errors, never "latest".
public enum Presets {
    /// Preset ids admitted so far, all at version 1 (S12 since SC06).
    public static let admitted = ["S01", "S02", "S07", "S09", "S11", "S12"]

    /// Expands a request into a complete specification; throws on unknown presets or invalid combinations.
    public static func expand(_ request: MapRequest) throws(MapError) -> MapSpec {
        guard request.schemaVersion == 1 else { throw .unsupported("schemaVersion \(request.schemaVersion)") }
        let base = try defaults(for: request.preset)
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
        guard let resolvedSubject = subject else { throw .invalid("no subject; give one or choose a preset") }
        guard let resolvedExtent = extent else { throw .invalid("no extent; give one or choose a preset") }
        guard let resolvedLayers = layers else { throw .invalid("no layers; give a list (possibly empty) or choose a preset") }
        var ids = Set<String>()
        for layer in resolvedLayers where !ids.insert(layer.id).inserted { throw .invalid("layer id \(layer.id) repeated") }
        if case .fitSubject = resolvedExtent, case .world = resolvedSubject {
            throw .invalid("fitSubject needs a subject other than the world; use extent world")
        }
        return MapSpec(
            schemaVersion: 1, preset: request.preset, subject: resolvedSubject, extent: resolvedExtent,
            focus: request.focus ?? base.focus, projection: request.projection ?? base.projection,
            layers: resolvedLayers, frame: request.frame, theme: request.theme ?? base.theme,
            labels: request.labels ?? .off, decorations: request.decorations ?? base.decorations)
    }

    struct Defaults {
        var subject: Subject?
        var extent: Extent?
        var focus: FocusMode = .none
        var projection: ProjectionRequest = .automatic(goal: .reference)
        var layers: [LayerSpec]?
        var theme: ThemeRef = .reference
        var decorations: [Decoration] = []
        var requiresFeatureSubject = false
    }

    static func defaults(for preset: PresetRef?) throws(MapError) -> Defaults {
        guard let preset else { return Defaults() }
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
