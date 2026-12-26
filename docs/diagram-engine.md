# Swift-Cartography as a Swift-DiagramKit engine (`MapDiagrams`)

Product `MapDiagrams`, type `MapDiagramEngine`, language `map`.

| | |
|---|---|
| Fence / files | `map` / `*.map.json` |
| Source | a MapRequest in its JSON wire form ([declarations](declarations.md)), `schemaVersion` 1, plus an optional `inputs` member with author points and paths (`{"<input id>": [{"id", "geometry", "label"?}]}`) |
| Data maps | one `data` member draws thirteen types from choropleths to distance rings ([data maps](data-maps.md)) |
| Size | the document's `frame`, else `DiagramRequest.chartSize`, else 800 × 500 pt |
| Data | Natural Earth Standard (1:50m), bundled through `CartographyStandard`; `MapDiagramEngine.registrations(pack:)` takes another pack such as `try CartographyDetail.pack()` |
| Engine version | `swift-cartography-0.5.0+<pack id>`, for example `swift-cartography-0.5.0+natural-earth-v5.1.2-standard-50m-r2` |
| Platforms | resolution and SVG everywhere (`MapDiagramEngine.resolve`, `svg(for:)`); `render` draws the PDF with CoreGraphics and CoreText, so on Linux it reports `DiagramError.engine` |
| SVG | yes; labels are text that names Fira Sans with fallbacks, so it is not outlined |
| PDF | one page, vector geometry, labels as searchable text (Fira Sans where installed, else the system face; CoreText shapes and falls back per script) |
| Dark appearance | no dark theme of its own; a style with a dark `background` draws a dark map |
| `DiagramRequest.style` | the map in the colours of the document (`MapColors`): `background` is page and land, `ink` names and legends, `lineColor` borders and coastlines, `accent` focus, author features and data marks, `palette` political classes, named areas and the second colour of diverging and bivariate scales. `fills` give the classes and named areas of their palette colour a gradient or a pattern; areas whose colour stands for a number stay plain. Water takes the blue among them, else a shade of grey; on data maps it is grey when the accent is blue. A layer style, a data colour or scale colours in the map win. Font and text size stay: Fira Sans placed the names |
| `idPrefix` | validated; the SVG has no IDs |
| Errors | JSON syntax with line and column; declaration errors name their JSON path (`$.layers[0].source.role: unknown value …`) |
| Source limit | 262,144 UTF-8 bytes |

Examples: [Examples/MapDiagrams](../Examples/MapDiagrams) (six reference maps, thirteen data maps `data-*.map.json`, and one invalid document: `invalid-unknown-preset.map.json`).

Limitations: labels were placed with Fira Sans advances; a PDF or SVG drawn without Fira Sans may differ slightly in width (estimated widths are counted in the label receipt). Scripts outside Fira Sans (CJK, Arabic, Thai, …) use calibrated estimates.
