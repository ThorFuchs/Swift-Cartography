// SPDX-License-Identifier: Apache-2.0
import CartographyStandard
import CartographyMap

// Opens the bundled pack and draws South Africa; prints the pack id and the SVG size.
let pack = try CartographyStandard.pack()
let request = try MapWire.decodeRequest(Array("""
{"schemaVersion": 1, "preset": {"id": "S07", "version": 1},
 "subject": {"kind": "features", "refs": [{"kind": "admin0", "namespace": "iso3166-1:alpha3", "value": "ZAF"}]},
 "frame": {"width": 400, "height": 300, "unit": "pt", "padding": 10}}
""".utf8))
let svg = SVGRenderer().render(try MapResolver(pack: pack).resolve(try Presets.expand(request)))
print("\(pack.manifest.id) \(svg.utf8.count)")
