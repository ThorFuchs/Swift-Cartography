// SPDX-License-Identifier: Apache-2.0
//
// cartography-map: resolves a MapRequest JSON against a pack and writes SVG.
//
//   cartography-map render <request.json> --pack <standard|detail|pack.scpack> [--inputs <inputs.json>] [--out <file.svg>] [--simplify <units>] [--refined] [--dark] [--spec] [--receipt]
//
// --spec prints the canonical expanded MapSpec, --receipt the resolution receipt (projection, layers, diagnostics).
import CartographyMap
import CartographyNaturalEarth
import CartographyDetail
import CartographyStandard

/// `standard` and `detail` open the bundled, pinned packs (SC07); anything else is a pack file.
func openPack(_ argument: String) throws -> NaturalEarthPack {
    switch argument {
    case "standard": return try CartographyStandard.pack()
    case "detail": return try CartographyDetail.pack()
    default: return try NaturalEarthPack(bytes: [UInt8](try Data(contentsOf: URL(fileURLWithPath: argument))))
    }
}
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
func values(_ flag: String) -> [String] { args.indices.filter { args[$0] == flag && $0 + 1 < args.count }.map { args[$0 + 1] } }

// cartography-map compare <request.json>... --standard <pack> --detail <pack> [--outline <layer>]... [--size WxH]...
// prints one Markdown row per request and size (V06 detail comparison).
if args.first == "compare" {
    guard let standardPath = value("--standard"), let detailPath = value("--detail") else {
        FileHandle.standardError.write(Data("usage: cartography-map compare <request.json>... --standard <pack> --detail <pack> [--outline layer]... [--size WxH]...\n".utf8))
        exit(64)
    }
    do {
        let standard = MapResolver(pack: try openPack(standardPath))
        let detail = MapResolver(pack: try openPack(detailPath))
        let flagged = Set(args.indices.filter { args[$0].hasPrefix("--") }.map { $0 + 1 })
        let requests = args.indices.dropFirst().filter { !args[$0].hasPrefix("--") && !flagged.contains($0) }.map { args[$0] }
        let outlines = Set(values("--outline").isEmpty ? ["coastlines"] : values("--outline"))
        let sizes = values("--size").compactMap { s -> (Double, Double)? in
            let p = s.split(separator: "x").compactMap { Double($0) }
            return p.count == 2 ? (p[0], p[1]) : nil
        }
        print("| request | frame | vertices 50m → 10m | visible parts 50m → 10m | SVG KiB 50m → 10m | SVG KiB at LOD 0.25 | time s 50m → 10m | deviation median / p95 / max | beyond 0.5 |")
        print("|---|---|---|---|---|---|---|---|---|")
        for path in requests {
            var request = try MapWire.decodeRequest([UInt8](try Data(contentsOf: URL(fileURLWithPath: path))))
            let original = request.frame
            for (w, h) in sizes.isEmpty ? [(original.width, original.height)] : sizes {
                request.frame = try MapFrame(width: w, height: h, unit: original.unit, padding: original.padding * w / original.width)
                let c = try DetailComparison.compare(try Presets.expand(request), standard: standard, detail: detail, outlineLayers: outlines)
                func f(_ v: Double, _ d: Int = 2) -> String { String(format: "%.\(d)f", v) }
                let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
                print("| \(name) | \(Int(w))×\(Int(h)) | \(c.standard.vertices) → \(c.detail.vertices) | \(c.standard.visibleParts) → \(c.detail.visibleParts) | \(c.standard.svgBytes / 1024) → \(c.detail.svgBytes / 1024) | \(c.standard.simplifiedSVGBytes / 1024) → \(c.detail.simplifiedSVGBytes / 1024) | \(f(c.standard.seconds)) → \(f(c.detail.seconds)) | \(f(c.deviationMedian)) / \(f(c.deviationP95)) / \(f(c.deviationMax)) | \(f(100 * c.beyondTolerance, 1)) % |")
            }
        }
    } catch {
        FileHandle.standardError.write(Data("compare failed: \(error)\n".utf8))
        exit(1)
    }
    exit(0)
}
guard args.first == "render", args.count >= 2, let packPath = value("--pack") else {
    FileHandle.standardError.write(Data("usage: cartography-map render <request.json> --pack <standard|detail|pack.scpack> [--out file.svg] [--refined] [--dark] [--spec] [--receipt]\n".utf8))
    exit(64)
}
do {
    let request = try MapWire.decodeRequest([UInt8](try Data(contentsOf: URL(fileURLWithPath: args[1]))))
    let spec = try Presets.expand(request)
    let pack = try openPack(packPath)
    let inputs = try value("--inputs").map { try MapWire.decodeInputs([UInt8](try Data(contentsOf: URL(fileURLWithPath: $0)))) } ?? [:]
    var resolver = MapResolver(pack: pack, inputs: inputs)
    if args.contains("--refined") { resolver.finish = .refined }
    if args.contains("--dark") { resolver.colors = .refinedDark }
    let map = try resolver.resolve(spec)
    let svg = SVGRenderer(simplification: value("--simplify").flatMap(Double.init)).render(map)
    if let out = value("--out") { try Data(svg.utf8).write(to: URL(fileURLWithPath: out)) } else if !args.contains("--spec") && !args.contains("--receipt") { print(svg, terminator: "") }
    if args.contains("--spec") { print(try MapWire.canonical(spec)) }
    if args.contains("--receipt") {
        for p in map.panes.isEmpty ? [map.projection] : map.panes {
            print("projection \(p.kind)\(p.chosenAutomatically ? " (automatic)" : "") rotate \(p.rotation) scale \(p.scale) translate \(p.translate)")
        }
        for l in map.layers {
            let filter = l.filteredOut + l.filterUnknown > 0 ? ", filtered out \(l.filteredOut), undecided \(l.filterUnknown)" : ""
            print("layer \(l.id) \(l.source): selected \(l.selected), drawn \(l.drawn), clipped away \(l.clippedAway)\(filter)\(l.omitted ? ", omitted" : "")")
        }
        if let r = map.labels {
            print("labels locale \(r.locale ?? "original") fallbacks \(r.fallbackLocales) density \(r.density.rawValue) zoom \(r.zoom)")
            for l in r.layers {
                let why = l.suppressed.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ")
                let keys = l.nameKeys.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                print("labels \(l.id) [\(l.labelClass)]: candidates \(l.candidates), placed \(l.placed); suppressed: \(why.isEmpty ? "none" : why); names: \(keys); fallbacks \(l.fallbacks), estimated widths \(l.estimatedWidths), missing fields \(l.missingFields)")
            }
        }
        for d in map.diagnostics { print("diagnostic \(d)") }
    }
} catch {
    FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
    exit(1)
}
