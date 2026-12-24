// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO

extension MapWire {
    /// The canonical JSON of an expanded MapSpec: every field explicit, members
    /// sorted, list order kept, numbers in shortest round-trip form. Two specs
    /// with the same semantics serialize to the same bytes; a native request and
    /// its wire form expand to the same canonical spec.
    public static func canonical(_ spec: MapSpec) throws(MapError) -> String {
        return try specValue(spec).serialized
    }

    static func specValue(_ s: MapSpec) throws(MapError) -> JSONValue {
        var members: [(String, JSONValue)] = [
            ("schemaVersion", num(Double(s.schemaVersion))),
            ("subject", try subjectValue(s.subject)),
            ("extent", extentValue(s.extent)),
            ("focus", obj([("mode", .string(s.focus.rawValue))])),
            ("projection", projectionValue(s.projection)),
            ("layers", .array(s.layers.map(layerValue))),
            ("frame", obj([("width", num(s.frame.width)), ("height", num(s.frame.height)),
                           ("unit", .string(s.frame.unit.rawValue)), ("padding", num(s.frame.padding))])),
            ("theme", obj([("id", .string(s.theme.id)), ("version", num(Double(s.theme.version)))])),
            ("labels", labelsValue(s.labels)),
            ("decorations", .array(s.decorations.map(decorationValue))),
        ]
        if let p = s.preset { members.append(("preset", obj([("id", .string(p.id)), ("version", num(Double(p.version)))]))) }
        if let d = s.data { members.append(("data", try dataValue(d))) }
        return obj(members)
    }

    static func labelsValue(_ l: LabelPolicy) -> JSONValue {
        guard l.mode == .on else { return obj([("mode", .string("off"))]) }
        var m: [(String, JSONValue)] = [
            ("mode", .string("on")), ("fallbackLocales", .array(l.fallbackLocales.map { .string($0) })),
            ("density", .string(l.density.rawValue)), ("padding", num(l.padding)),
            ("overrides", .array(l.overrides.map { obj([("ref", featureRefValue($0.ref)), ("text", .string($0.text))]) })),
        ]
        if let locale = l.locale { m.append(("locale", .string(locale))) }
        return obj(m)
    }

    static func featureRefValue(_ r: FeatureRef) -> JSONValue {
        obj([("kind", .string(r.kind)), ("namespace", .string(r.namespace.rawValue)), ("value", .string(r.value))])
    }

    static func obj(_ members: [(String, JSONValue)]) -> JSONValue {
        .object(members.sorted { Array($0.0.utf8).lexicographicallyPrecedes(Array($1.0.utf8)) }.map { (key: $0.0, value: $0.1) })
    }

    static func num(_ v: Double) -> JSONValue { .number(JSONNumber(v)) }

    static func coordinateValue(_ c: GeoCoordinate) -> JSONValue { .array([num(c.longitude.degrees), num(c.latitude.degrees)]) }

    static func boundsValue(_ b: BoundsSpec) -> JSONValue {
        obj([("west", num(b.west)), ("south", num(b.south)), ("east", num(b.east)), ("north", num(b.north)),
             ("longitudeMode", .string(b.longitudeMode.rawValue))])
    }

    static func subjectValue(_ s: Subject) throws(MapError) -> JSONValue {
        switch s {
        case .world: return obj([("kind", .string("world"))])
        case .features(let refs):
            return obj([("kind", .string("features")), ("refs", .array(refs.map(featureRefValue)))])
        case .bounds(let b): return obj([("kind", .string("bounds")), ("bounds", boundsValue(b))])
        case .geometry: throw .unsupported("canonical JSON of a geometry subject (wire form not frozen)")
        }
    }

    static func extentValue(_ e: Extent) -> JSONValue {
        switch e {
        case .world: obj([("kind", .string("world"))])
        case .fitSubject: obj([("kind", .string("fitSubject"))])
        case .bounds(let b): obj([("kind", .string("bounds")), ("bounds", boundsValue(b))])
        case .hemisphere(let c): obj([("kind", .string("hemisphere")), ("center", coordinateValue(c))])
        case .twinHemispheres(let m): obj([("kind", .string("twinHemispheres")), ("dividingMeridian", num(m))])
        case .fitData: obj([("kind", .string("fitData"))])
        }
    }

    static func projectionValue(_ p: ProjectionRequest) -> JSONValue {
        switch p {
        case .automatic(let goal): obj([("kind", .string("automatic")), ("goal", .string(goal.rawValue))])
        case .equalEarth(let cm): obj([("kind", .string("equalEarth")), ("centralMeridian", num(cm))])
        case .equirectangular(let cm): obj([("kind", .string("equirectangular")), ("centralMeridian", num(cm))])
        case .orthographic(let c): obj([("kind", .string("orthographic")), ("center", coordinateValue(c)), ("rollDegrees", num(0))])
        case .naturalEarth1(let cm): obj([("kind", .string("naturalEarth1")), ("centralMeridian", num(cm))])
        case .albers(let parallels, let cm):
            obj([("kind", .string("albers")), ("standardParallels", parallels.map { .array($0.map(num)) } ?? .null),
                 ("centralMeridian", cm.map(num) ?? .null)])
        case .azimuthalEqualArea(let c): obj([("kind", .string("azimuthalEqualArea")), ("center", coordinateValue(c))])
        case .azimuthalEquidistant(let c): obj([("kind", .string("azimuthalEquidistant")), ("center", coordinateValue(c))])
        }
    }

    static func layerValue(_ l: LayerSpec) -> JSONValue {
        let source: JSONValue = switch l.source {
        case .catalog(let role): obj([("kind", .string("catalog")), ("role", .string(role.rawValue))])
        case .subject: obj([("kind", .string("subject"))])
        case .input(let id): obj([("kind", .string("input")), ("id", .string(id))])
        }
        var style: [(String, JSONValue)] = []
        let s = l.style
        if let v = s.fill { style.append(("fill", .string(v.description))) }
        if let v = s.stroke { style.append(("stroke", .string(v.description))) }
        if let v = s.strokeWidth { style.append(("strokeWidth", num(v))) }
        if let v = s.opacity { style.append(("opacity", num(v))) }
        if let v = s.markerSize { style.append(("marker", obj([("shape", .string("circle")), ("size", num(v))]))) }
        var focus: [(String, JSONValue)] = []
        if let v = s.focusFill { focus.append(("fill", .string(v.description))) }
        if let v = s.focusStroke { focus.append(("stroke", .string(v.description))) }
        if !focus.isEmpty { style.append(("focus", obj(focus))) }
        if let v = s.coloring { style.append(("coloring", .string(v.rawValue))) }
        let legend: JSONValue = switch l.legend {
        case .automatic: obj([("mode", .string("automatic"))])
        case .hidden: obj([("mode", .string("hidden"))])
        case .label(let text): obj([("mode", .string("label")), ("label", .string(text))])
        }
        var members: [(String, JSONValue)] = [("legend", legend)]
        if let f = l.filter { members.append(("filter", filterValue(f))) }
        return obj(members + [("id", .string(l.id)), ("source", source), ("selection", .string(l.selection.rawValue)),
                    ("requirement", .string(l.requirement.rawValue)), ("portrayal", .string(l.portrayal.rawValue)),
                    ("style", obj(style)),
                    ("labels", obj([("mode", .string(l.labels.mode.rawValue)), ("fields", .array(l.labels.fields.map { .string($0.rawValue) }))]))])
    }

    static func filterValue(_ f: LayerFilter) -> JSONValue {
        switch f {
        case .ids(let refs): obj([("op", .string("ids")), ("refs", .array(refs.map(featureRefValue)))])
        case .featureClass(let v): obj([("op", .string("featureClass")), ("values", .array(v.map { .string($0) }))])
        case .capitalStatus(let v): obj([("op", .string("capitalStatus")), ("values", .array(v.map { .string($0.rawValue) }))])
        case .rank(let r): obj([("op", .string("rank")), ("rankKind", .string("normalizedImportance")), ("maxRank", num(Double(r)))])
        case .adminWithin(let ref): obj([("op", .string("adminWithin")), ("ref", featureRefValue(ref)), ("relation", .string("direct"))])
        case .intersectsBounds(let b): obj([("op", .string("intersectsBounds")), ("bounds", boundsValue(b))])
        case .region(let scheme, let v): obj([("op", .string("region")), ("scheme", .string(scheme.rawValue)), ("values", .array(v.map { .string($0) }))])
        case .and(let t): obj([("op", .string("and")), ("terms", .array(t.map(filterValue)))])
        case .or(let t): obj([("op", .string("or")), ("terms", .array(t.map(filterValue)))])
        case .not(let t): obj([("op", .string("not")), ("term", filterValue(t))])
        }
    }

    static func decorationValue(_ d: Decoration) -> JSONValue {
        switch d {
        case .water: obj([("kind", .string("water"))])
        case .sphereOutline: obj([("kind", .string("sphereOutline"))])
        case .graticule(let a, let b): obj([("kind", .string("graticule")), ("longitudeStep", num(a)), ("latitudeStep", num(b))])
        case .locatorInset(let corner, let d, let m):
            obj([("kind", .string("locatorInset")), ("corner", .string(corner.rawValue)), ("diameter", num(d)), ("margin", num(m))])
        case .legend(let corner, let title):
            obj([("kind", .string("legend")), ("corner", .string(corner.rawValue))] + (title.map { [("title", JSONValue.string($0))] } ?? []))
        }
    }
}
