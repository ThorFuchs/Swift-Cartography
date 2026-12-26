// SPDX-License-Identifier: Apache-2.0
import CartographyIO
import CartographyMap
import CartographyNaturalEarth
import CartographyStandard
import DiagramKit
import Foundation

extension DiagramLanguage {
    /// Maps of Swift-Cartography: one `*.map.json` document per map.
    public static let map = DiagramLanguage(id: "map")!
}

/// Swift-Cartography as a Swift-DiagramKit engine: map declarations drawn natively,
/// next to Mermaid, Vega-Lite, Temporal and the other engines.
///
/// ```swift
/// let registry = try DiagramRegistry(MapDiagramEngine.registrations)
/// let source = #"{"schemaVersion": 1, "preset": {"id": "S02", "version": 1}}"#
/// let artwork = try await registry.render(DiagramRequest(language: .map, source: source))
/// ```
///
/// - Language `map`: fence `map`, files `*.map.json`. The source is a MapRequest in its JSON
///   wire form (docs/declarations.md) with one optional extra member, `inputs`, holding author
///   features in the form of `MapWire.decodeInputs`.
/// - The size comes from the document's `frame`, else from `DiagramRequest/chartSize`, else
///   800 × 500 points.
/// - Data: the Natural Earth Standard pack (1:50m) that this product links. For the Detail pack,
///   register ``registrations(pack:catalogID:)`` with `try CartographyDetail.pack()`.
/// - Maps draw with their declared theme in light and dark appearance alike (no dark theme yet).
///   `DiagramRequest/style` draws them in the colours of the document (``CartographyMap/MapColors``):
///   its background, ink, line colour, accent, palette and fills. Colours that the map sets win; the font stays
///   Fira Sans, whose widths placed the names, and so does the text size. The request's `idPrefix` keeps the
///   IDs of gradients and patterns apart when a page shows several maps.
/// - SVG on every platform. The PDF page is drawn with CoreGraphics and CoreText (labels as
///   searchable text in Fira Sans where installed, else the system face with font fallback), so
///   ``render(_:)`` needs an Apple platform; elsewhere it reports `DiagramError/engine(_:)` and
///   ``svg(for:pack:)`` still draws the map.
@MainActor
public final class MapDiagramEngine: DiagramEngine {
    /// The version of the engine's output; it belongs in every persistent cache key.
    public nonisolated static let engineVersion = "swift-cartography-0.7.0"
    public nonisolated static let packageName = "Swift-Cartography"
    /// The longest source the engine accepts, in UTF-8 bytes (author inputs included).
    public nonisolated static let maximumSourceLength = 262_144
    /// The size when neither the document nor the request sets one.
    public nonisolated static let defaultSize = (width: 800.0, height: 500.0)

    /// The descriptor for a given pack (its id is the upstream version: the data snapshot).
    public nonisolated static func descriptor(packID: String) -> DiagramEngineDescriptor {
        DiagramEngineDescriptor(
            language: .map, displayName: "Map", engineVersion: "\(engineVersion)+\(packID)", upstreamVersion: packID,
            package: packageName, fenceNames: ["map"], fileExtensions: ["map.json"], sourceFormat: .json,
            maximumSourceLength: maximumSourceLength, supportsDarkAppearance: false)
    }

    /// The descriptor with the bundled Standard pack.
    public nonisolated static var descriptor: DiagramEngineDescriptor { descriptor(packID: CartographyStandard.packID) }

    /// The map engine with the bundled Standard pack, opened on first use.
    public nonisolated static var registrations: [DiagramRegistry.Registration] {
        [DiagramRegistry.Registration(descriptor: descriptor) { MapDiagramEngine(pack: nil) }]
    }

    /// The map engine with another pack, such as `try CartographyDetail.pack()`.
    public nonisolated static func registrations(pack: NaturalEarthPack) -> [DiagramRegistry.Registration] {
        [DiagramRegistry.Registration(descriptor: descriptor(packID: pack.manifest.id)) { MapDiagramEngine(pack: pack) }]
    }

    private let explicitPack: NaturalEarthPack?
    private var cache: [DiagramRequest: Result<DiagramArtwork, DiagramError>] = [:]
    private var cacheOrder: [DiagramRequest] = []
    /// The most results ``cached(_:)`` keeps.
    public var cacheLimit = 32

    /// `pack` nil: the bundled Standard pack.
    public init(pack: NaturalEarthPack? = nil) {
        explicitPack = pack
    }

    /// The Standard pack, opened and verified once.
    nonisolated static let standardPack: Result<NaturalEarthPack, DiagramError> = {
        do { return .success(try CartographyStandard.pack()) } catch { return .failure(.engine("opening the Standard pack: \(error)")) }
    }()

    /// Draws a `map` request as SVG (all platforms) or PDF (Apple); results are cached by request.
    public func render(_ request: DiagramRequest) async throws -> DiagramArtwork {
        guard request.language == .map else { throw DiagramError.unsupportedLanguage(request.language) }
        if let cached = cache[request] { return try cached.get() }
        let pack = explicitPack
        let result = await Task.detached(priority: Task.currentPriority) {
            Self.artwork(for: request, pack: pack)
        }.value
        try Task.checkCancellation()
        if case .failure(let error) = result, error.isTransient { throw error }
        store(result, for: request)
        return try result.get()
    }

    /// The cached result of an earlier render, if any.
    public func cached(_ request: DiagramRequest) -> Result<DiagramArtwork, DiagramError>? { cache[request] }

    /// Opens the pack so the first map draws quickly.
    public func prewarm() async {
        if explicitPack == nil { _ = await Task.detached { Self.standardPack }.value }
    }

    /// Empties the result cache.
    public func reset() {
        cache.removeAll()
        cacheOrder.removeAll()
    }

    private func store(_ result: Result<DiagramArtwork, DiagramError>, for request: DiagramRequest) {
        guard cacheLimit > 0 else { return }
        if cache.updateValue(result, forKey: request) == nil { cacheOrder.append(request) }
        while cacheOrder.count > cacheLimit { cache[cacheOrder.removeFirst()] = nil }
    }

    // MARK: Resolution (every platform)

    /// Parses, validates and resolves a request against `pack` (nil: the bundled Standard pack),
    /// synchronously on the calling thread. `finish` chooses how the map is finished.
    public nonisolated static func resolve(_ request: DiagramRequest, pack: NaturalEarthPack? = nil, finish: MapFinish = .refined) throws(DiagramError) -> ResolvedMap {
        guard request.language == .map else { throw .unsupportedLanguage(request.language) }
        if let prefix = request.idPrefix, !isValidIDPrefix(prefix) {
            throw .invalidOptions("idPrefix must be 1 to 64 ASCII letters, digits, - or _, starting with a letter")
        }
        if let size = request.chartSize {
            guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
                  size.width <= 16_384, size.height <= 16_384 else {
                throw .invalidOptions("chartSize must be greater than 0 and at most 16384 points")
            }
        }
        let bytes = Array(request.source.utf8)
        guard bytes.count <= maximumSourceLength else { throw .tooLong(limit: maximumSourceLength) }
        let json: JSONValue
        do {
            json = try JSONValue(parsing: bytes)
        } catch {
            throw .parse(diagnostic(error.message, byteOffset: error.offset, in: request.source))
        }
        let colors = try colors(of: request.style)
        guard case .object(var members) = json else { throw .parse(DiagramDiagnostic(message: "$: a map document is a JSON object")) }
        let catalog: NaturalEarthPack
        if let pack { catalog = pack } else { catalog = try standardPack.get() }
        var inputs: [String: [AuthorFeature]] = [:]
        do throws(MapError) {
            if let i = members.firstIndex(where: { $0.key == "inputs" }) {
                inputs = try MapWire.decodeInputs(json: members[i].value, path: "$.inputs")
                members.remove(at: i)
            }
            if !members.contains(where: { $0.key == "frame" }) {
                let w = request.chartSize?.width ?? defaultSize.width, h = request.chartSize?.height ?? defaultSize.height
                members.append((key: "frame", value: .object([(key: "width", value: .number(JSONNumber(w))),
                                                              (key: "height", value: .number(JSONNumber(h))),
                                                              (key: "unit", value: .string("pt"))])))
            }
            let spec = try Presets.expand(try MapWire.decodeRequest(json: .object(members)))
            var resolver = MapResolver(pack: catalog, inputs: inputs)
            resolver.colors = colors
            resolver.finish = finish
            return try resolver.resolve(spec)
        } catch {
            throw .parse(DiagramDiagnostic(message: error.description))
        }
    }

    /// The map's SVG, on every platform.
    public nonisolated static func svg(for request: DiagramRequest, pack: NaturalEarthPack? = nil, finish: MapFinish = .refined) throws(DiagramError) -> String {
        SVGRenderer(idPrefix: request.idPrefix ?? "").render(try resolve(request, pack: pack, finish: finish))
    }

    /// Draws a request synchronously: SVG and one PDF page.
    public nonisolated static func artwork(for request: DiagramRequest, pack: NaturalEarthPack?, finish: MapFinish = .refined) -> Result<DiagramArtwork, DiagramError> {
        do throws(DiagramError) {
            let map = try resolve(request, pack: pack, finish: finish)
            let svg = SVGRenderer(idPrefix: request.idPrefix ?? "").render(map)
            #if canImport(CoreGraphics) && canImport(CoreText)
            guard let pdf = MapPDFRenderer.pdf(map.scene, title: map.spec.preset.map { "\($0.id) v\($0.version)" },
                                               attribution: map.catalogID) else {
                throw DiagramError.engine("drawing the PDF failed")
            }
            let version = "\(engineVersion)+\(map.catalogID ?? "no-catalog")"
            return .success(DiagramArtwork(language: .map, pdf: pdf, svg: svg, width: map.scene.frame.width,
                                           height: map.scene.frame.height, engineVersion: version))
            #else
            _ = svg
            throw DiagramError.engine("maps draw their PDF with CoreGraphics; use MapDiagramEngine.svg(for:) on this platform")
            #endif
        } catch {
            return .failure(error)
        }
    }

    // MARK: Helpers

    /// The colours of a document style. A colour with alpha counts as the opaque one: a map has no transparent paints.
    nonisolated static func colors(of style: DiagramStyle?) throws(DiagramError) -> MapColors? {
        guard let style, !style.isEmpty else { return nil }
        do { try style.validate() } catch let error as DiagramError { throw error } catch { throw .invalidOptions("\(error)") }
        func paint(_ c: DiagramColor) -> Paint { .rgb(c.red, c.green, c.blue) }
        return MapColors(background: style.background.map(paint), ink: style.ink.map(paint), line: style.lineColor.map(paint),
                         accent: style.accent.map(paint), palette: style.palette.map(paint), fills: fills(of: style))
    }

    /// A JSON syntax error at a byte offset, with 1-based line and UTF-16 column.
    nonisolated static func diagnostic(_ message: String, byteOffset: Int, in source: String) -> DiagramDiagnostic {
        let utf8 = Array(source.utf8)
        let end = min(max(byteOffset, 0), utf8.count)
        let prefix = String(decoding: utf8[0..<end], as: UTF8.self)
        let lines = prefix.split(separator: "\n", omittingEmptySubsequences: false)
        let line = lines.count, column = (lines.last.map { $0.utf16.count } ?? 0) + 1
        return DiagramDiagnostic(message: message, line: line, column: column, utf16Offset: prefix.utf16.count)
    }

    /// Whether `prefix` is 1 to 64 ASCII letters, digits, `-` or `_`, starting with a letter.
    nonisolated static func isValidIDPrefix(_ prefix: String) -> Bool {
        let bytes = Array(prefix.utf8)
        func letter(_ b: UInt8) -> Bool { (0x61...0x7A).contains(b) || (0x41...0x5A).contains(b) }
        return (1...64).contains(bytes.count) && letter(bytes[0])
            && bytes.allSatisfy { letter($0) || (0x30...0x39).contains($0) || $0 == 0x2D || $0 == 0x5F }
    }
}
