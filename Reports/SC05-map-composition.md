# SC05 — Map composition (part 1: geometry, without labels)

Date: 2026-12-20. Module `CartographyMap`, CLI `cartography-map`, tests `CartographyMapTests`.

## What exists

- **Declarations.** `MapRequest` (author form) → `Presets.expand` → `MapSpec` (normalized form). Frame, subject (world, features, bounds, native geometry), extent (world, fitSubject, bounds), projection request (automatic with goal `reference`/`globe`, or Equal Earth, Equirectangular, Orthographic), theme (`reference`, `politicalAtlas`), decorations (water, graticule, sphere outline) and layers bound to a catalog role, the subject or author inputs.
- **Presets.** S01 world reference, S02 world political, S07 country outline, S09 country locator, S11 regional window, each at version 1. Preset fields are replaced, never merged; duplicate layer ids, a world subject with `fitSubject`, S07/S09 without a feature subject and S11 without extent or layers are errors.
- **Wire form.** `MapWire.decodeRequest` is strict: unknown members, `null`, wrong types and unsupported values fail with a JSON path. `MapWire.canonical` writes the sorted-key canonical MapSpec. Native and wire declarations of every example expand to the same canonical spec.
- **Resolver.** Subject aliases (`naturalEarth:adm0A3`, `iso3166-1:alpha2/alpha3`, feature id) resolve exactly or fail as `notFound`/`ambiguous`. The automatic reference projection picks Equal Earth for the world and Orthographic centred on the view for regions up to 120° × 90°. Fitting uses the sphere, the subject or a great-circle-sampled bounds polygon; windows clip to the frame.
- **Planar scene.** Area fill comes from the clipped polygons. Area strokes come from the rings projected as lines and split at source cuts (edges along ±180° or a pole), so seams, horizons and frame cuts are never stroked. Highlight items are drawn again on top. Every layer has a receipt (features in, items out, requirement) and the map carries diagnostics.
- **SVG.** `SVGRenderer(digits: 2)` writes deterministic SVG with one `<g data-layer>` per layer, separate fill and stroke paths and title/description attribution.

## Evidence

| Slice | Examples | Checks |
|---|---|---|
| World reference | `world-political.json`, `world-pacific.json` (S02, central meridian 150°) | MAPCOLOR7 classes; no source cut stroked at central meridians 0°, 150° and −170° |
| Regional reference / window | `regional-europe.json` (S11, −12…32° E, 34…62° N) | Antimeridian window clip; sphere outline omitted with a diagnostic |
| Country silhouette / locator | `country-outline-zaf.json` (S07), `country-locator-zaf.json` (S09), `pacific-fiji.json` | South Africa = 2 polygons with the Lesotho hole inside the content rect; highlight drawn last; Fiji across 180° |
| Point / path | `point-path-route.json` + inputs | Great-circle route splits into 2 lines at central meridian 0° and stays 1 line at 180° |

- Golden SVGs for three slices from the fixture pack (`Tests/CartographyMapTests/Fixtures`), compared with a 0.011 numeric tolerance; repeated rendering is byte-identical.
- Full `swift test` on Linux (Swift 6.4.2): 114 tests green, 16 of them in SC05. `swift build -c release` green.
- CLI render times with the Standard pack: world about 0.75 s, other examples 0.05–0.35 s.

## HOLD (not in this part)

- Labels, placement and collision/coverage evidence (SC05b); `labels: "on"` is an error until then.
- Multilingual names in labels (SC05b).
- Typed attribute filters on layers (rejected by the wire reader).
- Legend, insets, hemisphere extent and projections beyond the three admitted ones.
- Boundaries companion layer for disputed lines.
- Self-intersection and hole containment of source polygons are still not checked (from SC03).
