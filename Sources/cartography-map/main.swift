// SPDX-License-Identifier: Apache-2.0
//
// cartography-map: resolves a MapRequest JSON against a pack and writes SVG.
//
//   cartography-map render <request.json> --pack <pack.scpack> [--inputs <inputs.json>] [--out <file.svg>] [--spec] [--receipt]
//
// --spec prints the canonical expanded MapSpec, --receipt the resolution receipt (projection, layers, diagnostics).
import CartographyMap
import CartographyNaturalEarth
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
guard args.first == "render", args.count >= 2, let packPath = value("--pack") else {
    FileHandle.standardError.write(Data("usage: cartography-map render <request.json> --pack <pack.scpack> [--out file.svg] [--spec] [--receipt]\n".utf8))
    exit(64)
}
do {
    let request = try MapWire.decodeRequest([UInt8](try Data(contentsOf: URL(fileURLWithPath: args[1]))))
    let spec = try Presets.expand(request)
    let pack = try NaturalEarthPack(bytes: [UInt8](try Data(contentsOf: URL(fileURLWithPath: packPath))))
    let inputs = try value("--inputs").map { try MapWire.decodeInputs([UInt8](try Data(contentsOf: URL(fileURLWithPath: $0)))) } ?? [:]
    let map = try MapResolver(pack: pack, inputs: inputs).resolve(spec)
    let svg = SVGRenderer().render(map)
    if let out = value("--out") { try Data(svg.utf8).write(to: URL(fileURLWithPath: out)) } else if !args.contains("--spec") && !args.contains("--receipt") { print(svg, terminator: "") }
    if args.contains("--spec") { print(try MapWire.canonical(spec)) }
    if args.contains("--receipt") {
        let p = map.projection
        print("projection \(p.kind)\(p.chosenAutomatically ? " (automatic)" : "") rotate \(p.rotation) scale \(p.scale) translate \(p.translate)")
        for l in map.layers { print("layer \(l.id) \(l.source): selected \(l.selected), drawn \(l.drawn), clipped away \(l.clippedAway)\(l.omitted ? ", omitted" : "")") }
        if let r = map.labels {
            print("labels locale \(r.locale ?? "original") fallbacks \(r.fallbackLocales) density \(r.density.rawValue) zoom \(r.zoom)")
            for l in r.layers {
                let why = l.suppressed.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue) \($0.value)" }.joined(separator: ", ")
                let keys = l.nameKeys.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                print("labels \(l.id) [\(l.labelClass)]: candidates \(l.candidates), placed \(l.placed); suppressed: \(why.isEmpty ? "none" : why); names: \(keys); fallbacks \(l.fallbacks), estimated widths \(l.estimatedWidths)")
            }
        }
        for d in map.diagnostics { print("diagnostic \(d)") }
    }
} catch {
    FileHandle.standardError.write(Data("render failed: \(error)\n".utf8))
    exit(1)
}
