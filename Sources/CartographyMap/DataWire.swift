// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyIO

/// The JSON form of a data layer (docs/data-maps.md), strict like the rest of the request.
extension MapWire {
    private static let dataMembers: Set<String> = ["type", "above", "color", "legend"]

    static func data(_ v: JSONValue, _ path: String) throws(MapError) -> DataLayer {
        let type = try string(try object(v, path, allowed: nil)["type"], path + ".type")
        func members(_ own: String...) throws(MapError) -> [String: JSONValue] { try object(v, path, allowed: dataMembers.union(own)) }
        let content: DataLayer.Content
        var o: [String: JSONValue]
        /// Decodes every row; `make` gets the row's members and path.
        func rows<T>(_ allowed: Set<String>, _ make: ([String: JSONValue], String) throws(MapError) -> T) throws(MapError) -> [T] {
            var out: [T] = []
            let list = try array(try required(o["rows"], path + ".rows"), path + ".rows")
            guard list.count <= DataLayer.maximumRows else { throw .wire(path: path + ".rows", reason: "more than \(DataLayer.maximumRows) rows") }
            out.reserveCapacity(list.count)
            for (i, item) in list.enumerated() {
                let p = "\(path).rows[\(i)]"
                out.append(try make(try object(item, p, allowed: allowed), p))
            }
            return out
        }
        func optional(_ key: String, _ fallback: Double) throws(MapError) -> Double { try o[key].map { (n: JSONValue) throws(MapError) -> Double in try number(n, path + "." + key) } ?? fallback }
        func scale() throws(MapError) -> ColorScale { try o["scale"].map { (s: JSONValue) throws(MapError) -> ColorScale in try colorScale(s, path + ".scale") } ?? .automatic }
        func namespace() throws(MapError) -> FeatureRef.Namespace? {
            try o["regions"].map { (n: JSONValue) throws(MapError) -> FeatureRef.Namespace in try enumValue(n, path + ".regions", FeatureRef.Namespace.init(rawValue:)) }
        }
        switch type {
        case "choropleth":
            o = try members("rows", "regions", "scale")
            let refs = try namespace()
            content = .choropleth(try rows(["region", "geometry", "value"]) { (r, p) throws(MapError) -> RegionValue in
                RegionValue(try region(r, refs, p), value: try r["value"].map { (n: JSONValue) throws(MapError) -> Double in try number(n, p + ".value") })
            }, scale: try scale())
        case "bivariateChoropleth":
            o = try members("rows", "regions", "classes", "names", "colors")
            let refs = try namespace()
            let names = try object(try required(o["names"], path + ".names"), path + ".names", allowed: ["a", "b"])
            var colors: [[Paint]] = []
            if let c = o["colors"] {
                for (i, row) in try array(c, path + ".colors").enumerated() { colors.append(try paints(row, "\(path).colors[\(i)]")) }
            }
            content = .bivariateChoropleth(try rows(["region", "geometry", "a", "b"]) { (r, p) throws(MapError) -> RegionClasses in
                RegionClasses(try region(r, refs, p), a: try int(try required(r["a"], p + ".a"), p + ".a"), b: try int(try required(r["b"], p + ".b"), p + ".b"))
            }, classes: try o["classes"].map { (n: JSONValue) throws(MapError) -> Int in try int(n, path + ".classes") } ?? 3,
               names: (a: try string(names["a"], path + ".names.a"), b: try string(names["b"], path + ".names.b")), colors: colors)
        case "densityContours":
            o = try members("rows", "bandwidth", "levels")
            content = .densityContours(try rows(["lon", "lat"], lonLat), bandwidth: try optional("bandwidth", 20),
                                       levels: try o["levels"].map { (n: JSONValue) throws(MapError) -> Int in try int(n, path + ".levels") } ?? 6)
        case "hexbin":
            o = try members("rows", "radius", "scale")
            content = .hexbin(try rows(["lon", "lat"], lonLat), radius: try optional("radius", 12), scale: try scale())
        case "boundingBoxes":
            o = try members("rows")
            content = .boundingBoxes(try rows(["place", "west", "south", "east", "north", "longitudeMode"]) { (r, p) throws(MapError) -> NamedBounds in
                NamedBounds(try string(r["place"], p + ".place"), try box(r, p))
            })
        case "gridContours", "gridRaster":
            o = try members("bounds", "columns", "rows", "values", "scale")
            let b = try object(try required(o["bounds"], path + ".bounds"), path + ".bounds", allowed: ["west", "south", "east", "north", "longitudeMode"])
            var values: [Double] = []
            for (i, n) in try array(try required(o["values"], path + ".values"), path + ".values").enumerated() { values.append(try number(n, "\(path).values[\(i)]")) }
            let grid: GeoGrid
            do {
                grid = try GeoGrid(bounds: try box(b, path + ".bounds"), columns: try int(try required(o["columns"], path + ".columns"), path + ".columns"),
                                   rows: try int(try required(o["rows"], path + ".rows"), path + ".rows"), values: values)
            } catch { throw located(error, path) }
            content = type == "gridRaster" ? .gridRaster(grid, scale: try scale()) : .gridContours(grid, scale: try scale())
        case "voronoi":
            o = try members("rows")
            content = .voronoi(try rows(["site", "lon", "lat"], site))
        case "valuedRoute":
            o = try members("rows", "scale")
            content = .valuedRoute(try rows(["route", "order", "lon", "lat", "value"]) { (r, p) throws(MapError) -> RouteWaypoint in
                RouteWaypoint(route: try string(r["route"], p + ".route"), order: try int(try required(r["order"], p + ".order"), p + ".order"),
                              try lonLat(r, p), value: try number(try required(r["value"], p + ".value"), p + ".value"))
            }, scale: try scale())
        case "vectorArrows":
            o = try members("rows", "maximumLength")
            content = .vectorArrows(try rows(["lon", "lat", "direction", "magnitude"]) { (r, p) throws(MapError) -> GeoVector in
                GeoVector(try lonLat(r, p), direction: try number(try required(r["direction"], p + ".direction"), p + ".direction"),
                          magnitude: try number(try required(r["magnitude"], p + ".magnitude"), p + ".magnitude"))
            }, maximumLength: try optional("maximumLength", 30))
        case "spikes":
            o = try members("rows", "maximumHeight")
            content = .spikes(try rows(["lon", "lat", "value", "label"], measured), maximumHeight: try optional("maximumHeight", 60))
        case "proportionalSymbols":
            o = try members("rows", "maximumRadius")
            content = .proportionalSymbols(try rows(["lon", "lat", "value", "label"], measured), maximumRadius: try optional("maximumRadius", 22))
        case "distanceRings":
            o = try members("center", "rows", "rings")
            let c = try object(try required(o["center"], path + ".center"), path + ".center", allowed: ["site", "lon", "lat"])
            var rings: [Double] = []
            if let r = o["rings"] { for (i, n) in try array(r, path + ".rings").enumerated() { rings.append(try number(n, "\(path).rings[\(i)]")) } }
            content = .distanceRings(center: try site(c, path + ".center"), sites: o["rows"] == nil ? [] : try rows(["site", "lon", "lat"], site), rings: rings)
        default:
            throw .wire(path: path + ".type", reason: "unknown data type \(type)")
        }
        do {
            return try DataLayer(content, above: try o["above"].map { (a: JSONValue) throws(MapError) -> String in try string(a, path + ".above") },
                                 color: try o["color"].map { (c: JSONValue) throws(MapError) -> Paint in try paint(c, path + ".color") },
                                 legend: try o["legend"].map { (l: JSONValue) throws(MapError) -> DataLegend in try dataLegend(l, path + ".legend") } ?? .automatic)
        } catch { throw located(error, path) }
    }

    /// `error` with the JSON path it belongs to, unless it already has one.
    private static func located(_ error: MapError, _ path: String) -> MapError {
        guard case .invalid(let message) = error else { return error }
        return .wire(path: path, reason: message.hasPrefix("data: ") ? String(message.dropFirst(6)) : message)
    }

    private static func region(_ r: [String: JSONValue], _ namespace: FeatureRef.Namespace?, _ p: String) throws(MapError) -> DataRegion {
        let id = try string(r["region"], p + ".region")
        guard let g = r["geometry"] else {
            guard let namespace else { throw .wire(path: p + ".geometry", reason: "required, unless regions names the codes of the catalog") }
            return .catalog(FeatureRef(namespace: namespace, value: id))
        }
        guard namespace == nil else { throw .wire(path: p + ".geometry", reason: "either regions or a geometry per row, not both") }
        let document: GeoJSONDocument
        do { document = try GeoJSONDecoder().decode(g.serialized) } catch { throw .wire(path: p + ".geometry", reason: error.description) }
        guard case .geometry(let geometry) = document.content, MapResolver.isAreal(geometry) else { throw .wire(path: p + ".geometry", reason: "expected a GeoJSON Polygon or MultiPolygon") }
        return .area(id: id, geometry: geometry)
    }

    private static func lonLat(_ r: [String: JSONValue], _ p: String) throws(MapError) -> GeoCoordinate {
        do {
            return try GeoCoordinate(longitude: try number(try required(r["lon"], p + ".lon"), p + ".lon"), latitude: try number(try required(r["lat"], p + ".lat"), p + ".lat"))
        } catch let error as MapError { throw error } catch { throw .wire(path: p, reason: "\(error)") }
    }

    private static func site(_ r: [String: JSONValue], _ p: String) throws(MapError) -> NamedSite {
        NamedSite(try string(r["site"], p + ".site"), try lonLat(r, p))
    }

    private static func measured(_ r: [String: JSONValue], _ p: String) throws(MapError) -> SiteValue {
        SiteValue(try lonLat(r, p), value: try number(try required(r["value"], p + ".value"), p + ".value"),
                  label: try r["label"].map { (l: JSONValue) throws(MapError) -> String in try string(l, p + ".label") })
    }

    /// Bounds whose `longitudeMode` may be left out when it is `normal`.
    private static func box(_ r: [String: JSONValue], _ p: String) throws(MapError) -> BoundsSpec {
        func edge(_ key: String) throws(MapError) -> Double { try number(try required(r[key], p + "." + key), p + "." + key) }
        let mode = try r["longitudeMode"].map { (m: JSONValue) throws(MapError) -> BoundsSpec.LongitudeMode in try enumValue(m, p + ".longitudeMode", BoundsSpec.LongitudeMode.init(rawValue:)) }
        do {
            return try BoundsSpec(west: try edge("west"), south: try edge("south"), east: try edge("east"), north: try edge("north"), longitudeMode: mode ?? .normal)
        } catch { throw located(error, p) }
    }

    private static func paint(_ v: JSONValue, _ p: String) throws(MapError) -> Paint {
        do { return try Paint(hex: try string(v, p)) } catch { throw located(error, p) }
    }

    private static func paints(_ v: JSONValue, _ p: String) throws(MapError) -> [Paint] {
        var out: [Paint] = []
        for (i, c) in try array(v, p).enumerated() { out.append(try paint(c, "\(p)[\(i)]")) }
        return out
    }

    private static func colorScale(_ v: JSONValue, _ path: String) throws(MapError) -> ColorScale {
        let kind = try string(try object(v, path, allowed: nil)["kind"], path + ".kind")
        let own: Set<String> = switch kind { case "diverging": ["midpoint", "domain"]; case "classes": ["breaks"]; default: ["domain"] }
        let o = try object(v, path, allowed: own.union(["kind", "colors", "missing"]))
        var domain: ClosedRange<Double>?
        if let d = o["domain"] {
            let ends = try array(d, path + ".domain")
            guard ends.count == 2 else { throw .wire(path: path + ".domain", reason: "expected [low, high]") }
            let lo = try number(ends[0], path + ".domain[0]"), hi = try number(ends[1], path + ".domain[1]")
            guard lo < hi else { throw .wire(path: path + ".domain", reason: "low must be less than high") }
            domain = lo...hi
        }
        let mapping: ColorScale.Kind
        switch kind {
        case "sequential": mapping = .sequential(domain: domain)
        case "diverging": mapping = .diverging(midpoint: try number(try required(o["midpoint"], path + ".midpoint"), path + ".midpoint"), domain: domain)
        case "classes":
            var breaks: [Double] = []
            for (i, b) in try array(try required(o["breaks"], path + ".breaks"), path + ".breaks").enumerated() { breaks.append(try number(b, "\(path).breaks[\(i)]")) }
            mapping = .classes(breaks: breaks)
        default: throw .wire(path: path + ".kind", reason: "unknown value \(kind)")
        }
        do {
            return try ColorScale(mapping, colors: try o["colors"].map { (c: JSONValue) throws(MapError) -> [Paint] in try paints(c, path + ".colors") } ?? [],
                                  missing: try o["missing"].map { (c: JSONValue) throws(MapError) -> Paint in try paint(c, path + ".missing") } ?? ColorScale.defaultMissing)
        } catch { throw located(error, path) }
    }

    private static func dataLegend(_ v: JSONValue, _ path: String) throws(MapError) -> DataLegend {
        let o = try object(v, path, allowed: ["mode", "corner", "title", "unit"])
        if let m = o["mode"] {
            switch try string(m, path + ".mode") {
            case "shown": break
            case "hidden":
                guard o.count == 1 else { throw .wire(path: path, reason: "a hidden legend takes no other members") }
                return .hidden
            case let other: throw .wire(path: path + ".mode", reason: "unknown value \(other)")
            }
        }
        func text(_ key: String) throws(MapError) -> String? { try o[key].map { (t: JSONValue) throws(MapError) -> String in try string(t, path + "." + key) } }
        return .shown(corner: try o["corner"].map { (c: JSONValue) throws(MapError) -> InsetCorner in try enumValue(c, path + ".corner", InsetCorner.init(rawValue:)) },
                      title: try text("title"), unit: try text("unit"))
    }

    // MARK: Canonical form

    static func dataValue(_ d: DataLayer) throws(MapError) -> JSONValue {
        var m: [(String, JSONValue)] = [("type", .string(d.content.type))]
        func place(_ c: GeoCoordinate) -> [(String, JSONValue)] { [("lon", num(c.longitude.degrees)), ("lat", num(c.latitude.degrees))] }
        func regional(_ regions: [DataRegion], _ values: (Int) -> [(String, JSONValue)]) throws(MapError) {
            var namespaces = Set<FeatureRef.Namespace>(), rows: [JSONValue] = [], areas = 0
            for (i, region) in regions.enumerated() {
                var row = [("region", JSONValue.string(region.id))] + values(i)
                switch region {
                case .catalog(let ref):
                    guard ref.kind == "admin0" else { throw .unsupported("canonical JSON of data regions of kind \(ref.kind)") }
                    namespaces.insert(ref.namespace)
                case .area(_, let geometry):
                    areas += 1
                    row.append(("geometry", try areaValue(geometry)))
                }
                rows.append(obj(row))
            }
            guard namespaces.count + min(areas, 1) == 1 else { throw .unsupported("canonical JSON of data regions from several sources") }
            if let namespace = namespaces.first { m.append(("regions", .string(namespace.rawValue))) }
            m.append(("rows", .array(rows)))
        }
        func rows<T>(_ list: [T], _ make: (T) -> [(String, JSONValue)]) { m.append(("rows", .array(list.map { obj(make($0)) }))) }
        func measured(_ s: SiteValue) -> [(String, JSONValue)] { place(s.coordinate) + [("value", num(s.value))] + (s.label.map { [("label", JSONValue.string($0))] } ?? []) }
        func named(_ s: NamedSite) -> [(String, JSONValue)] { [("site", .string(s.name))] + place(s.coordinate) }
        switch d.content {
        case .choropleth(let list, let scale):
            try regional(list.map(\.region)) { i in list[i].value.map { [("value", num($0))] } ?? [] }
            m.append(("scale", scaleValue(scale)))
        case .bivariateChoropleth(let list, let classes, let names, let colors):
            try regional(list.map(\.region)) { [("a", num(Double(list[$0].a))), ("b", num(Double(list[$0].b)))] }
            m += [("classes", num(Double(classes))), ("names", obj([("a", .string(names.a)), ("b", .string(names.b))]))]
            if !colors.isEmpty { m.append(("colors", .array(colors.map(paintsValue)))) }
        case .densityContours(let points, let bandwidth, let levels):
            rows(points, place)
            m += [("bandwidth", num(bandwidth)), ("levels", num(Double(levels)))]
        case .hexbin(let points, let radius, let scale):
            rows(points, place)
            m += [("radius", num(radius)), ("scale", scaleValue(scale))]
        case .boundingBoxes(let list):
            rows(list) { row in
                guard case .object(let edges) = boundsValue(row.bounds) else { return [] }
                return [("place", .string(row.name))] + edges.map { ($0.key, $0.value) }
            }
        case .gridContours(let grid, let scale), .gridRaster(let grid, let scale):
            m += [("bounds", boundsValue(grid.bounds)), ("columns", num(Double(grid.columns))), ("rows", num(Double(grid.rows))),
                  ("values", .array(grid.values.map(num))), ("scale", scaleValue(scale))]
        case .voronoi(let sites): rows(sites, named)
        case .valuedRoute(let list, let scale):
            rows(list) { [("route", .string($0.route)), ("order", num(Double($0.order))), ("value", num($0.value))] + place($0.coordinate) }
            m.append(("scale", scaleValue(scale)))
        case .vectorArrows(let list, let length):
            rows(list) { place($0.coordinate) + [("direction", num($0.direction)), ("magnitude", num($0.magnitude))] }
            m.append(("maximumLength", num(length)))
        case .spikes(let list, let height):
            rows(list, measured)
            m.append(("maximumHeight", num(height)))
        case .proportionalSymbols(let list, let radius):
            rows(list, measured)
            m.append(("maximumRadius", num(radius)))
        case .distanceRings(let center, let sites, let rings):
            m.append(("center", obj(named(center))))
            rows(sites, named)
            if !rings.isEmpty { m.append(("rings", .array(rings.map(num)))) }
        }
        if let above = d.above { m.append(("above", .string(above))) }
        if let color = d.color { m.append(("color", .string(color.description))) }
        switch d.legend {
        case .hidden: m.append(("legend", obj([("mode", .string("hidden"))])))
        case .shown(let corner, let title, let unit):
            var l: [(String, JSONValue)] = [("mode", .string("shown"))]
            if let corner { l.append(("corner", .string(corner.rawValue))) }
            if let title { l.append(("title", .string(title))) }
            if let unit { l.append(("unit", .string(unit))) }
            m.append(("legend", obj(l)))
        }
        return obj(m)
    }

    private static func paintsValue(_ p: [Paint]) -> JSONValue { .array(p.map { .string($0.description) }) }

    private static func scaleValue(_ s: ColorScale) -> JSONValue {
        func range(_ d: ClosedRange<Double>?) -> [(String, JSONValue)] { d.map { [("domain", .array([num($0.lowerBound), num($0.upperBound)]))] } ?? [] }
        var m: [(String, JSONValue)] = switch s.kind {
        case .sequential(let d): [("kind", .string("sequential"))] + range(d)
        case .diverging(let mid, let d): [("kind", .string("diverging")), ("midpoint", num(mid))] + range(d)
        case .classes(let breaks): [("kind", .string("classes")), ("breaks", .array(breaks.map(num)))]
        }
        if !s.colors.isEmpty { m.append(("colors", paintsValue(s.colors))) }
        m.append(("missing", .string(s.missing.description)))
        return obj(m)
    }

    private static func areaValue(_ g: GeoGeometry) throws(MapError) -> JSONValue {
        guard case .place(let place) = g, place.edges == .coordinateLinear else { throw .unsupported("canonical JSON of a data region that is not a coordinate-linear area") }
        let polygons = place.polygons.map { JSONValue.array($0.rings.map { .array($0.vertices.map(coordinateValue)) }) }
        return polygons.count == 1 ? obj([("type", .string("Polygon")), ("coordinates", polygons[0])])
                                   : obj([("type", .string("MultiPolygon")), ("coordinates", .array(polygons))])
    }
}
