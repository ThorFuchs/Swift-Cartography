// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO

/// The JSON wire form of MapRequest (declarations.md §3) and the canonical JSON of MapSpec.
///
/// Decoding is strict: unknown members, unknown enum values, duplicate keys
/// (rejected by the JSON reader), wrong types and non-finite numbers are errors
/// that name their JSON path. `null` is never a reset.
public enum MapWire {
    /// Decodes an already parsed request (for documents that embed a MapRequest).
    public static func decodeRequest(json: JSONValue) throws(MapError) -> MapRequest {
        try request(json, "$")
    }

    /// Decodes already parsed author inputs (`{"<input id>": [{id, geometry, label?}]}`) at `path`.
    public static func decodeInputs(json: JSONValue, path: String = "$") throws(MapError) -> [String: [AuthorFeature]] {
        try inputs(json, path)
    }

    /// Decodes a request from UTF-8 JSON (strict reader: duplicate keys and unknown members are errors).
    public static func decodeRequest(_ bytes: some Sequence<UInt8>) throws(MapError) -> MapRequest {
        let json: JSONValue
        do {
            json = try JSONValue(parsing: bytes)
        } catch {
            throw .wire(path: "$", reason: error.description)
        }
        return try request(json, "$")
    }

    static func request(_ v: JSONValue, _ path: String) throws(MapError) -> MapRequest {
        let o = try object(v, path, allowed: ["schemaVersion", "preset", "subject", "extent", "focus", "projection",
                                              "layers", "frame", "theme", "labels", "decorations", "data"])
        guard let sv = o["schemaVersion"] else { throw .wire(path: path + ".schemaVersion", reason: "required") }
        let schemaVersion = try int(sv, path + ".schemaVersion")
        guard schemaVersion == 1 else { throw .wire(path: path + ".schemaVersion", reason: "unsupported schema version \(schemaVersion)") }
        guard let f = o["frame"] else { throw .wire(path: path + ".frame", reason: "required") }
        var r = MapRequest(frame: try frame(f, path + ".frame"))
        if let p = o["preset"] {
            let po = try object(p, path + ".preset", allowed: ["id", "version"])
            r.preset = PresetRef(id: try string(po["id"], path + ".preset.id"), version: try int(try required(po["version"], path + ".preset.version"), path + ".preset.version"))
        }
        if let s = o["subject"] { r.subject = try subject(s, path + ".subject") }
        if let e = o["extent"] { r.extent = try extent(e, path + ".extent") }
        if let f = o["focus"] {
            let fo = try object(f, path + ".focus", allowed: ["mode"])
            r.focus = try enumValue(fo["mode"], path + ".focus.mode", FocusMode.init(rawValue:))
        }
        if let p = o["projection"] { r.projection = try projection(p, path + ".projection") }
        if let l = o["layers"] {
            let items = try array(l, path + ".layers")
            var layers: [LayerSpec] = []
            for (i, item) in items.enumerated() { layers.append(try layer(item, "\(path).layers[\(i)]")) }
            r.layers = layers
        }
        if let t = o["theme"] {
            let to = try object(t, path + ".theme", allowed: ["id", "version"])
            r.theme = ThemeRef(id: try string(to["id"], path + ".theme.id"), version: try int(try required(to["version"], path + ".theme.version"), path + ".theme.version"))
        }
        if let l = o["labels"] { r.labels = try labels(l, path + ".labels") }
        if let d = o["decorations"] {
            var out: [Decoration] = []
            for (i, item) in try array(d, path + ".decorations").enumerated() { out.append(try decoration(item, "\(path).decorations[\(i)]")) }
            r.decorations = out
        }
        if let d = o["data"] { r.data = try data(d, path + ".data") }
        return r
    }

    static func labels(_ v: JSONValue, _ path: String) throws(MapError) -> LabelPolicy {
        let lo = try object(v, path, allowed: ["mode", "locale", "fallbackLocales", "density", "padding", "overrides", "nameForm"])
        if lo["nameForm"] != nil { throw .unsupported("\(path).nameForm (short and formal names are not admitted yet)") }
        let mode = try enumValue(lo["mode"], path + ".mode", LabelMode.init(rawValue:))
        if mode == .off, lo.count > 1 { throw .wire(path: path, reason: "labels off takes no other members") }
        var fallbacks: [String] = []
        if let f = lo["fallbackLocales"] {
            for (i, item) in try array(f, path + ".fallbackLocales").enumerated() { fallbacks.append(try string(item, "\(path).fallbackLocales[\(i)]")) }
        }
        var overrides: [LabelOverride] = []
        if let list = lo["overrides"] {
            for (i, item) in try array(list, path + ".overrides").enumerated() {
                let p = "\(path).overrides[\(i)]"
                let oo = try object(item, p, allowed: ["ref", "text"])
                do {
                    overrides.append(try LabelOverride(ref: try featureRef(try required(oo["ref"], p + ".ref"), p + ".ref"), text: try string(oo["text"], p + ".text")))
                } catch {
                    if case .wire = error { throw error }
                    throw .wire(path: p, reason: error.description)
                }
            }
        }
        do {
            return try LabelPolicy(
                mode: mode, locale: try lo["locale"].map { (t: JSONValue) throws(MapError) -> String in try string(t, path + ".locale") },
                fallbackLocales: fallbacks,
                density: try lo["density"].map { (d: JSONValue) throws(MapError) -> LabelPolicy.Density in try enumValue(d, path + ".density", LabelPolicy.Density.init(rawValue:)) } ?? .normal,
                padding: try lo["padding"].map { (p: JSONValue) throws(MapError) -> Double in try number(p, path + ".padding") } ?? 2,
                overrides: overrides)
        } catch {
            if case .wire = error { throw error }
            throw .wire(path: path, reason: error.description)
        }
    }

    static func featureRef(_ v: JSONValue, _ p: String) throws(MapError) -> FeatureRef {
        let ro = try object(v, p, allowed: ["kind", "namespace", "value"])
        return FeatureRef(kind: try string(ro["kind"], p + ".kind"),
                          namespace: try enumValue(ro["namespace"], p + ".namespace", FeatureRef.Namespace.init(rawValue:)),
                          value: try string(ro["value"], p + ".value"))
    }

    static func layerLabels(_ v: JSONValue, _ path: String) throws(MapError) -> LayerLabelPolicy {
        let lo = try object(v, path, allowed: ["mode", "fields"])
        let mode = try lo["mode"].map { (m: JSONValue) throws(MapError) -> LayerLabelPolicy.Mode in try enumValue(m, path + ".mode", LayerLabelPolicy.Mode.init(rawValue:)) } ?? .inherit
        var fields: [LayerLabelPolicy.Field] = [.name]
        if let f = lo["fields"] {
            fields = []
            for (i, item) in try array(f, path + ".fields").enumerated() {
                fields.append(try enumValue(item, "\(path).fields[\(i)]", LayerLabelPolicy.Field.init(rawValue:)))
            }
        }
        do { return try LayerLabelPolicy(mode: mode, fields: fields) } catch { throw .wire(path: path, reason: error.description) }
    }

    static func frame(_ v: JSONValue, _ path: String) throws(MapError) -> MapFrame {
        let o = try object(v, path, allowed: ["width", "height", "unit", "padding"])
        let unit = try o["unit"].map { (u: JSONValue) throws(MapError) -> MapFrame.Unit in try enumValue(u, path + ".unit", MapFrame.Unit.init(rawValue:)) } ?? .pt
        do {
            return try MapFrame(width: try number(try required(o["width"], path + ".width"), path + ".width"),
                                height: try number(try required(o["height"], path + ".height"), path + ".height"),
                                unit: unit, padding: try o["padding"].map { (p: JSONValue) throws(MapError) -> Double in try number(p, path + ".padding") } ?? 0)
        } catch {
            throw .wire(path: path, reason: error.description)
        }
    }

    static func subject(_ v: JSONValue, _ path: String) throws(MapError) -> Subject {
        let kind = try string(try object(v, path, allowed: nil)["kind"], path + ".kind")
        switch kind {
        case "world":
            _ = try object(v, path, allowed: ["kind"])
            return .world
        case "features":
            let o = try object(v, path, allowed: ["kind", "refs"])
            let refs = try array(try required(o["refs"], path + ".refs"), path + ".refs")
            guard !refs.isEmpty else { throw .wire(path: path + ".refs", reason: "must not be empty") }
            var out: [FeatureRef] = []
            for (i, r) in refs.enumerated() { out.append(try featureRef(r, "\(path).refs[\(i)]")) }
            return .features(out)
        case "bounds":
            let o = try object(v, path, allowed: ["kind", "bounds"])
            return .bounds(try bounds(try required(o["bounds"], path + ".bounds"), path + ".bounds"))
        case "geometry":
            throw .wire(path: path, reason: "geometry subjects are native-only in SC05 (wire form not frozen)")
        default:
            throw .wire(path: path + ".kind", reason: "unknown subject kind \(kind)")
        }
    }

    static func extent(_ v: JSONValue, _ path: String) throws(MapError) -> Extent {
        let kind = try string(try object(v, path, allowed: nil)["kind"], path + ".kind")
        switch kind {
        case "world":
            _ = try object(v, path, allowed: ["kind"])
            return .world
        case "fitSubject":
            _ = try object(v, path, allowed: ["kind"])
            return .fitSubject
        case "bounds":
            let o = try object(v, path, allowed: ["kind", "bounds"])
            return .bounds(try bounds(try required(o["bounds"], path + ".bounds"), path + ".bounds"))
        case "hemisphere":
            let o = try object(v, path, allowed: ["kind", "center"])
            return .hemisphere(center: try coordinate(try required(o["center"], path + ".center"), path + ".center"))
        case "twinHemispheres":
            let o = try object(v, path, allowed: ["kind", "dividingMeridian"])
            let m = try o["dividingMeridian"].map { (d: JSONValue) throws(MapError) -> Double in try number(d, path + ".dividingMeridian") } ?? -20
            guard (-180...180).contains(m) else { throw .wire(path: path + ".dividingMeridian", reason: "must be in [-180, 180]") }
            return .twinHemispheres(dividingMeridian: m)
        case "fitData":
            _ = try object(v, path, allowed: ["kind"])
            return .fitData
        default:
            throw .unsupported("\(path).kind \(kind) (admitted: world, fitSubject, fitData, bounds, hemisphere, twinHemispheres)")
        }
    }

    static func projection(_ v: JSONValue, _ path: String) throws(MapError) -> ProjectionRequest {
        let kind = try string(try object(v, path, allowed: nil)["kind"], path + ".kind")
        switch kind {
        case "automatic":
            let o = try object(v, path, allowed: ["kind", "goal"])
            return .automatic(goal: try enumValue(o["goal"], path + ".goal", ProjectionGoal.init(rawValue:)))
        case "equalEarth", "equirectangular":
            let o = try object(v, path, allowed: ["kind", "centralMeridian"])
            let cm = try o["centralMeridian"].map { (c: JSONValue) throws(MapError) -> Double in try number(c, path + ".centralMeridian") } ?? 0
            return kind == "equalEarth" ? .equalEarth(centralMeridian: cm) : .equirectangular(centralMeridian: cm)
        case "orthographic":
            let o = try object(v, path, allowed: ["kind", "center", "rollDegrees"])
            if let roll = o["rollDegrees"], try number(roll, path + ".rollDegrees") != 0 {
                throw .unsupported("\(path).rollDegrees other than 0")
            }
            return .orthographic(center: try coordinate(try required(o["center"], path + ".center"), path + ".center"))
        case "naturalEarth1":
            let o = try object(v, path, allowed: ["kind", "centralMeridian"])
            let cm = try o["centralMeridian"].map { (c: JSONValue) throws(MapError) -> Double in try number(c, path + ".centralMeridian") } ?? 0
            return .naturalEarth1(centralMeridian: cm)
        case "albers":
            let o = try object(v, path, allowed: ["kind", "standardParallels", "centralMeridian"])
            let cm = try o["centralMeridian"].map { (c: JSONValue) throws(MapError) -> Double in try number(c, path + ".centralMeridian") }
            var parallels: [Double]?
            if let p = o["standardParallels"] {
                let items = try array(p, path + ".standardParallels")
                guard items.count == 2 else { throw .wire(path: path + ".standardParallels", reason: "expected two standard parallels") }
                parallels = try items.enumerated().map { (i, x) throws(MapError) -> Double in try number(x, "\(path).standardParallels[\(i)]") }
            }
            return .albers(standardParallels: parallels, centralMeridian: cm)
        case "azimuthalEqualArea", "azimuthalEquidistant":
            let o = try object(v, path, allowed: ["kind", "center"])
            let center = try coordinate(try required(o["center"], path + ".center"), path + ".center")
            return kind == "azimuthalEqualArea" ? .azimuthalEqualArea(center: center) : .azimuthalEquidistant(center: center)
        default:
            throw .unsupported("projection \(kind) (admitted: equalEarth, equirectangular, orthographic, naturalEarth1, albers, azimuthalEqualArea, azimuthalEquidistant, automatic)")
        }
    }

    static func layer(_ v: JSONValue, _ path: String) throws(MapError) -> LayerSpec {
        let o = try object(v, path, allowed: ["id", "source", "selection", "requirement", "portrayal", "style", "labels", "filter", "legend"])
        let filter = try o["filter"].map { (f: JSONValue) throws(MapError) -> LayerFilter in try layerFilter(f, path + ".filter") }
        var legend = LayerSpec.Legend.automatic
        if let l = o["legend"] {
            let lo = try object(l, path + ".legend", allowed: ["mode", "label"])
            switch try string(lo["mode"], path + ".legend.mode") {
            case "automatic":
                if lo["label"] != nil { throw .wire(path: path + ".legend.label", reason: "only with mode label") }
            case "hidden":
                if lo["label"] != nil { throw .wire(path: path + ".legend.label", reason: "only with mode label") }
                legend = .hidden
            case "label": legend = .label(try string(lo["label"], path + ".legend.label"))
            case let m: throw .wire(path: path + ".legend.mode", reason: "unknown value \(m)")
            }
        }
        let labels = try o["labels"].map { (l: JSONValue) throws(MapError) -> LayerLabelPolicy in try layerLabels(l, path + ".labels") } ?? .inherit
        let so = try object(try required(o["source"], path + ".source"), path + ".source", allowed: nil)
        let sourceKind = try string(so["kind"], path + ".source.kind")
        let source: LayerSpec.Source
        switch sourceKind {
        case "catalog":
            _ = try object(o["source"]!, path + ".source", allowed: ["kind", "role"])
            source = .catalog(try enumValue(so["role"], path + ".source.role", CatalogRole.init(rawValue:)))
        case "subject":
            _ = try object(o["source"]!, path + ".source", allowed: ["kind"])
            source = .subject
        case "input":
            _ = try object(o["source"]!, path + ".source", allowed: ["kind", "id"])
            source = .input(try string(so["id"], path + ".source.id"))
        default:
            throw .wire(path: path + ".source.kind", reason: "unknown source kind \(sourceKind)")
        }
        let style = try o["style"].map { (s: JSONValue) throws(MapError) -> LayerStyle in try layerStyle(s, path + ".style") } ?? .inherit
        do {
            return try LayerSpec(
                id: try string(o["id"], path + ".id"), source: source,
                selection: try o["selection"].map { (s: JSONValue) throws(MapError) -> LayerSpec.Selection in try enumValue(s, path + ".selection", LayerSpec.Selection.init(rawValue:)) } ?? .all,
                requirement: try o["requirement"].map { (s: JSONValue) throws(MapError) -> LayerSpec.Requirement in try enumValue(s, path + ".requirement", LayerSpec.Requirement.init(rawValue:)) } ?? .required,
                portrayal: try enumValue(o["portrayal"], path + ".portrayal", LayerSpec.Portrayal.init(rawValue:)),
                style: style, labels: labels, filter: filter, legend: legend)
        } catch {
            throw .wire(path: path, reason: error.description)
        }
    }

    static func layerFilter(_ v: JSONValue, _ path: String) throws(MapError) -> LayerFilter {
        let op = try string(try object(v, path, allowed: nil)["op"], path + ".op")
        func strings(_ o: [String: JSONValue], _ key: String) throws(MapError) -> [String] {
            var out: [String] = []
            for (i, item) in try array(try required(o[key], path + "." + key), path + "." + key).enumerated() {
                out.append(try string(item, "\(path).\(key)[\(i)]"))
            }
            return out
        }
        switch op {
        case "ids":
            let o = try object(v, path, allowed: ["op", "refs"])
            var refs: [FeatureRef] = []
            for (i, r) in try array(try required(o["refs"], path + ".refs"), path + ".refs").enumerated() {
                refs.append(try featureRef(r, "\(path).refs[\(i)]"))
            }
            return .ids(refs)
        case "featureClass":
            return .featureClass(try strings(try object(v, path, allowed: ["op", "values"]), "values"))
        case "capitalStatus":
            let o = try object(v, path, allowed: ["op", "values"])
            var out: [LayerFilter.CapitalStatus] = []
            for (i, item) in try array(try required(o["values"], path + ".values"), path + ".values").enumerated() {
                out.append(try enumValue(item, "\(path).values[\(i)]", LayerFilter.CapitalStatus.init(rawValue:)))
            }
            return .capitalStatus(out)
        case "rank":
            let o = try object(v, path, allowed: ["op", "maxRank", "rankKind"])
            if let k = o["rankKind"], try string(k, path + ".rankKind") != "normalizedImportance" {
                throw .wire(path: path + ".rankKind", reason: "only normalizedImportance is admitted")
            }
            return .rank(maxRank: try int(try required(o["maxRank"], path + ".maxRank"), path + ".maxRank"))
        case "adminWithin":
            let o = try object(v, path, allowed: ["op", "ref", "relation"])
            if let r = o["relation"], try string(r, path + ".relation") != "direct" {
                throw .unsupported("\(path).relation other than direct (no admitted admin hierarchy)")
            }
            return .adminWithin(try featureRef(try required(o["ref"], path + ".ref"), path + ".ref"))
        case "intersectsBounds":
            let o = try object(v, path, allowed: ["op", "bounds"])
            return .intersectsBounds(try bounds(try required(o["bounds"], path + ".bounds"), path + ".bounds"))
        case "and", "or":
            let o = try object(v, path, allowed: ["op", "terms"])
            var terms: [LayerFilter] = []
            let list = try array(try required(o["terms"], path + ".terms"), path + ".terms")
            guard list.count <= LayerFilter.maxTerms else { throw .wire(path: path + ".terms", reason: "more than \(LayerFilter.maxTerms) terms") }
            for (i, t) in list.enumerated() { terms.append(try layerFilter(t, "\(path).terms[\(i)]")) }
            return op == "and" ? .and(terms) : .or(terms)
        case "not":
            let o = try object(v, path, allowed: ["op", "term"])
            return .not(try layerFilter(try required(o["term"], path + ".term"), path + ".term"))
        case "region":
            let o = try object(v, path, allowed: ["op", "scheme", "values"])
            return .region(try enumValue(o["scheme"], path + ".scheme", LayerFilter.RegionScheme.init(rawValue:)), try strings(o, "values"))
        case "withinSubject":
            throw .unsupported("\(path).op withinSubject")
        default:
            throw .wire(path: path + ".op", reason: "unknown filter op \(op)")
        }
    }

    static func layerStyle(_ v: JSONValue, _ path: String) throws(MapError) -> LayerStyle {
        let o = try object(v, path, allowed: ["fill", "stroke", "strokeWidth", "opacity", "marker", "focus", "coloring"])
        func paint(_ v: JSONValue?, _ p: String) throws(MapError) -> Paint? {
            guard let v else { return nil }
            do { return try Paint(hex: try string(v, p)) } catch { throw .wire(path: p, reason: error.description) }
        }
        func positive(_ v: JSONValue?, _ p: String, max: Double) throws(MapError) -> Double? {
            guard let v else { return nil }
            let n = try number(v, p)
            guard n >= 0, n <= max else { throw .wire(path: p, reason: "must be in [0, \(max)]") }
            return n
        }
        var style = LayerStyle(fill: try paint(o["fill"], path + ".fill"), stroke: try paint(o["stroke"], path + ".stroke"),
                               strokeWidth: try positive(o["strokeWidth"], path + ".strokeWidth", max: 100),
                               opacity: try positive(o["opacity"], path + ".opacity", max: 1))
        if let m = o["marker"] {
            let mo = try object(m, path + ".marker", allowed: ["shape", "size"])
            if let shape = mo["shape"], try string(shape, path + ".marker.shape") != "circle" {
                throw .unsupported("\(path).marker.shape other than circle")
            }
            style.markerSize = try positive(mo["size"], path + ".marker.size", max: 100)
        }
        if let f = o["focus"] {
            let fo = try object(f, path + ".focus", allowed: ["fill", "stroke"])
            style.focusFill = try paint(fo["fill"], path + ".focus.fill")
            style.focusStroke = try paint(fo["stroke"], path + ".focus.stroke")
        }
        if let c = o["coloring"] {
            style.coloring = try enumValue(c, path + ".coloring", LayerStyle.Coloring.init(rawValue:))
        }
        return style
    }

    static func decoration(_ v: JSONValue, _ path: String) throws(MapError) -> Decoration {
        let kind = try string(try object(v, path, allowed: nil)["kind"], path + ".kind")
        switch kind {
        case "water":
            _ = try object(v, path, allowed: ["kind"])
            return .water
        case "sphereOutline":
            _ = try object(v, path, allowed: ["kind"])
            return .sphereOutline
        case "graticule":
            let o = try object(v, path, allowed: ["kind", "longitudeStep", "latitudeStep"])
            return .graticule(longitudeStep: try number(try required(o["longitudeStep"], path + ".longitudeStep"), path + ".longitudeStep"),
                              latitudeStep: try number(try required(o["latitudeStep"], path + ".latitudeStep"), path + ".latitudeStep"))
        case "locatorInset":
            let o = try object(v, path, allowed: ["kind", "corner", "diameter", "margin"])
            let corner = try o["corner"].map { (c: JSONValue) throws(MapError) -> InsetCorner in
                try enumValue(c, path + ".corner", InsetCorner.init(rawValue:))
            } ?? .bottomRight
            let diameter = try o["diameter"].map { (d: JSONValue) throws(MapError) -> Double in try number(d, path + ".diameter") } ?? 120
            let margin = try o["margin"].map { (d: JSONValue) throws(MapError) -> Double in try number(d, path + ".margin") } ?? 10
            return .locatorInset(corner: corner, diameter: diameter, margin: margin)
        case "legend":
            let o = try object(v, path, allowed: ["kind", "corner", "title"])
            let corner = try o["corner"].map { (c: JSONValue) throws(MapError) -> InsetCorner in
                try enumValue(c, path + ".corner", InsetCorner.init(rawValue:))
            } ?? .bottomLeft
            let title = try o["title"].map { (t: JSONValue) throws(MapError) -> String in try string(t, path + ".title") }
            if let title, title.allSatisfy(\.isWhitespace) { throw .wire(path: path + ".title", reason: "must not be empty") }
            return .legend(corner: corner, title: title)
        default:
            throw .unsupported("decoration \(kind) (admitted: water, graticule, sphereOutline, locatorInset, legend)")
        }
    }

    static func bounds(_ v: JSONValue, _ path: String) throws(MapError) -> BoundsSpec {
        let o = try object(v, path, allowed: ["west", "south", "east", "north", "longitudeMode"])
        do {
            return try BoundsSpec(
                west: try number(try required(o["west"], path + ".west"), path + ".west"),
                south: try number(try required(o["south"], path + ".south"), path + ".south"),
                east: try number(try required(o["east"], path + ".east"), path + ".east"),
                north: try number(try required(o["north"], path + ".north"), path + ".north"),
                longitudeMode: try enumValue(o["longitudeMode"], path + ".longitudeMode", BoundsSpec.LongitudeMode.init(rawValue:)))
        } catch {
            if case .wire = error { throw error }
            throw .wire(path: path, reason: error.description)
        }
    }

    static func coordinate(_ v: JSONValue, _ path: String) throws(MapError) -> GeoCoordinate {
        let a = try array(v, path)
        guard a.count == 2 else { throw .wire(path: path, reason: "a coordinate is [longitude, latitude]") }
        do {
            return try GeoCoordinate(longitude: try number(a[0], path + "[0]"), latitude: try number(a[1], path + "[1]"))
        } catch {
            throw .wire(path: path, reason: "\(error)")
        }
    }

    // MARK: Primitives

    static func object(_ v: JSONValue, _ path: String, allowed: Set<String>?) throws(MapError) -> [String: JSONValue] {
        guard case .object(let members) = v else { throw .wire(path: path, reason: "expected an object") }
        var out: [String: JSONValue] = [:]
        for m in members {
            if let allowed, !allowed.contains(m.key) { throw .wire(path: path + "." + m.key, reason: "unknown member") }
            if case .null = m.value { throw .wire(path: path + "." + m.key, reason: "null is not a value (omit the member instead)") }
            out[m.key] = m.value
        }
        return out
    }

    static func array(_ v: JSONValue, _ path: String) throws(MapError) -> [JSONValue] {
        guard let a = v.arrayValue else { throw .wire(path: path, reason: "expected an array") }
        return a
    }

    static func required(_ v: JSONValue?, _ path: String) throws(MapError) -> JSONValue {
        guard let v else { throw .wire(path: path, reason: "required") }
        return v
    }

    static func string(_ v: JSONValue?, _ path: String) throws(MapError) -> String {
        guard let s = v?.stringValue else { throw .wire(path: path, reason: v == nil ? "required" : "expected a string") }
        return s
    }

    static func number(_ v: JSONValue, _ path: String) throws(MapError) -> Double {
        guard let d = v.doubleValue, d.isFinite else { throw .wire(path: path, reason: "expected a finite number") }
        return d
    }

    static func int(_ v: JSONValue, _ path: String) throws(MapError) -> Int {
        guard let i = v.integerValue else { throw .wire(path: path, reason: "expected an integer") }
        return i
    }

    static func enumValue<T>(_ v: JSONValue?, _ path: String, _ make: (String) -> T?) throws(MapError) -> T {
        let s = try string(v, path)
        guard let value = make(s) else { throw .wire(path: path, reason: "unknown value \(s)") }
        return value
    }
}

extension MapWire {
    /// Author inputs: `{"<input id>": [{"id": "...", "geometry": {...}}]}` with the
    /// draft wire geometry of declarations.md §2 for points and paths
    /// (`{"type":"point","coordinate":[lon,lat]}`,
    /// `{"type":"path","edge":"greatCircle"|"coordinateLinear","coordinates":[[lon,lat],...]}`).
    public static func decodeInputs(_ bytes: some Sequence<UInt8>) throws(MapError) -> [String: [AuthorFeature]] {
        let json: JSONValue
        do { json = try JSONValue(parsing: bytes) } catch { throw .wire(path: "$", reason: error.description) }
        return try inputs(json, "$")
    }

    static func inputs(_ json: JSONValue, _ root: String) throws(MapError) -> [String: [AuthorFeature]] {
        var out: [String: [AuthorFeature]] = [:]
        for (id, list) in try object(json, root, allowed: nil) {
            var features: [AuthorFeature] = []
            var ids = Set<String>()
            for (i, item) in try array(list, "\(root).\(id)").enumerated() {
                let path = "\(root).\(id)[\(i)]"
                let o = try object(item, path, allowed: ["id", "geometry", "label"])
                let fid = try string(o["id"], path + ".id")
                guard ids.insert(fid).inserted else { throw .wire(path: path + ".id", reason: "repeated id \(fid)") }
                let label = try o["label"].map { (l: JSONValue) throws(MapError) -> String in try string(l, path + ".label") }
                if let label, label.allSatisfy(\.isWhitespace) { throw .wire(path: path + ".label", reason: "must not be empty") }
                features.append(AuthorFeature(id: fid, geometry: try geometry(try required(o["geometry"], path + ".geometry"), path + ".geometry"), label: label))
            }
            out[id] = features
        }
        return out
    }

    static func geometry(_ v: JSONValue, _ path: String) throws(MapError) -> GeoGeometry {
        let type = try string(try object(v, path, allowed: nil)["type"], path + ".type")
        switch type {
        case "point":
            let o = try object(v, path, allowed: ["type", "coordinate"])
            return .point(GeoPoint(try coordinate(try required(o["coordinate"], path + ".coordinate"), path + ".coordinate")))
        case "path":
            let o = try object(v, path, allowed: ["type", "edge", "closed", "coordinates"])
            let edge = try enumValue(o["edge"], path + ".edge", EdgeInterpolation.init(rawValue:))
            var coords: [GeoCoordinate] = []
            for (i, c) in try array(try required(o["coordinates"], path + ".coordinates"), path + ".coordinates").enumerated() {
                coords.append(try coordinate(c, "\(path).coordinates[\(i)]"))
            }
            if let closed = o["closed"], case .bool(true) = closed { throw .unsupported("\(path).closed paths (use a place)") }
            do { return .path(try GeoPath(coords, edges: edge)) } catch { throw .wire(path: path, reason: "\(error)") }
        default:
            throw .unsupported("\(path).type \(type) (points and paths in SC05)")
        }
    }
}
