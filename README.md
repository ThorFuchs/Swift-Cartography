# Swift-Cartography

Native, offline-first static cartography for authored documents, analytical graphics and presentations.

**Status (2026-12-20): SC01 domain, SC02 projection kernel, SC03 source admission, SC04 offline catalog, SC05 map composition, SC05b labels, SC06 (detail comparison, more projections, locator insets), SC07 distribution, SC08 release admission, SC01b topology and SC09 filters, legend and hemisphere maps implemented.** The Swift package has the geographic domain (`CartographyCore`), a strict GeoJSON adapter (`CartographyIO`) and a native projection kernel (`CartographyProjection`) and the offline catalog decoder (`CartographyNaturalEarth`); the eleven-layer Natural Earth roster (nine baseline layers and two boundary companions since SC09) is pinned, audited, mapped field by field and compiled reproducibly into Standard (50m) and Detail (10m) packs. `CartographyMap` turns declarative map requests into a planar scene and deterministic SVG. Labels are placed deterministically in any of the 26 Natural Earth languages with fallbacks. The packs ship as two separate SwiftPM resource products, `CartographyStandard` and `CartographyDetail` (SC07). Evidence: [SC01](Reports/SC01-domain.md), [SC02](Reports/SC02-projection.md), [SC03 inventory](Reports/SC03-natural-earth-inventory.md), [SC03 admission](Reports/SC03-admission.md), [SC04](Reports/SC04-offline-catalog.md), [SC05](Reports/SC05-map-composition.md), [SC05b](Reports/SC05b-labels.md), [SC06](Reports/SC06-detail-comparison.md), [SC06 part 2](Reports/SC06-projections-insets.md), [SC07](Reports/SC07-distribution.md), [SC08](Reports/SC08-release-admission.md), [SC01b](Reports/SC01b-topology.md), [SC09](Reports/SC09-filters-legend-hemispheres.md). Platforms, stable surfaces and version rules: [docs/support.md](docs/support.md). Release history: [CHANGELOG.md](CHANGELOG.md).

## Architecture baseline

- [SC-R3 — Architecture](docs/architecture.md): geographic ontology (Place, GeoPath, point, feature and identity), finite geometry, native projection pipeline, layer and label composition, proposed SwiftPM boundaries, data/version contracts.
- [SC-NE-R2 — Natural Earth](docs/natural-earth.md): cultural, physical and raster theme catalog, selected scale/pack strategy, metadata and localization, identity crosswalks, source locks and update pipeline.
- [SC-R3 — Qualification and implementation plan](docs/qualification.md): staged implementation, executable gates, render specimens, LOD comparison, storage/performance measurement and release discipline.

- [SC-R2 — Cartographic specimens and projection policy](docs/specimens.md): 27 proposed pure-vector map recipes, capability gates, projective suitability, semantic styling, cartographic palette and diagram-engine boundary.

- [SC-R3 — Declarative cartography surface](docs/declarations.md): typed geographic input, MapRequest/MapSpec, explicit preset and full declaration forms, geographic filters, projection/style/label properties, deterministic resolution.
- [SC-R3 declaration examples](Examples/MapDeclarations/SC-R3.json): fifteen illustrative preset, explicit, inset and author-input examples (not executable fixtures yet).

## Core direction

Geographic semantics are independent of map projection and styling. WGS 84 reference coordinates, explicit finite geometry and provider-independent feature identity are the source domain. A native Swift projection and clipping pipeline resolves one planar drawing scene for SVG and native adapters. Natural Earth is the first offline data provider, not the domain model. The selected distribution model has two alternative SwiftPM library products: CartographyStandard (curated 1:50,000,000 vectors, recommended default) and CartographyDetail (corresponding 1:10,000,000 vectors). Both bundle data at application build time through separate resource-bearing targets and use the same engine/provider API. Both compiled datasets will be published on GitHub as immutable release assets with checksums. The nine-layer initial roster includes country polygons, populated places, land, coastlines, rivers, lakes, elevation points, airports and ports. No runtime downloader or installation UI is planned for v1. The 110m data is a reference/fixture option, not a third shipping profile; custom geography remains usable without bundled data.

Reference maps: political and physical vector maps, country silhouettes/locators, feature gazetteers, arbitrary layer-selectable windows, geographic grids and insets. Data maps: thirteen types drawn from author-stated values, from choropleths and proportional symbols to contours, Voronoi cells and distance rings, each with its legend ([data maps](docs/data-maps.md)). Other engines can reuse the same projection, feature IDs and scene. Not a street navigation service, online tile engine, live GIS, geocoder, terrain renderer or satellite imagery product. No runtime JS dependency is planned.

## Engineering waves

- **SC01 — done:** typed coordinates, finite geometry with explicit edge models, seam/pole-aware bounds, diagnostics, GeoJSON adapter ([report](Reports/SC01-domain.md)).
- **SC02 — done:** rotation, antimeridian and horizon clipping, adaptive resampling, viewport clipping, fitting; Equirectangular, Equal Earth, Orthographic. Matches pinned d3-geo 3.1.2 within 10⁻⁹ output units on 40 cases ([report](Reports/SC02-projection.md)).
- **SC03 — done:** [source lock](Data/SourceLocks/natural-earth.json) (Natural Earth v5.1.2, 18 layers, SHA-256), [per-layer audit](Data/SourceInventory/), [50m/10m identity audit](Data/SourceInventory/crosswalk.json), [field maps](Data/FieldMaps/) with a disposition for every source field and finding ([admission](Reports/SC03-admission.md)).
- **SC04 — done:** [pack format](docs/pack-format.md), reproducible builder, Swift decoder and feature store with identity and name lookup, receipts and measurements: Standard 7.5 MiB (3.0 MiB gzip), Detail 41.3 MiB (18.3 MiB gzip) ([report](Reports/SC04-offline-catalog.md)).
- **SC05 part 1 — done:** MapRequest/MapSpec with presets S01, S02, S07, S09, S11, strict wire form, resolver, planar scene and SVG; the four vertical slices with golden SVGs ([report](Reports/SC05-map-composition.md)).
- **SC05b — done:** label policy and per-layer labels, multilingual names with fallback, pinned Fira Sans metrics, deterministic collision-free placement with suppression receipts ([report](Reports/SC05b-labels.md)).
- **SC06 part 1 — done:** Standard vs Detail comparison in six regions at three sizes, optional level of detail in SVG, physical preset S12, airport labels with IATA codes; fixed a misassigned hole in the Detail pack ([report](Reports/SC06-detail-comparison.md)).
- **SC06 part 2 — done:** Natural Earth I, Albers and azimuthal equal-area (D3 differential), automatic equal-area choice, locator globe inset ([report](Reports/SC06-projections-insets.md)).
- **SC07 — done:** `CartographyStandard` and `CartographyDetail` resource products with pinned packs, consumer isolation checks, release workflow that attaches packs and receipts ([report](Reports/SC07-distribution.md)).
- **Diagram engine:** `MapDiagrams` registers maps with Swift-DiagramKit: language `map`, SVG everywhere, PDF on Apple ([details](docs/diagram-engine.md)).
- **SC08 — done:** public API listings with a documentation gate, [support and version policy](docs/support.md), dependency and licence receipts, release-candidate gate in CI and before every tag ([report](Reports/SC08-release-admission.md)). Releases 0.1.0, 0.2.0, 0.3.0 (topology checks) and 0.4.0 (filters, legend, hemisphere maps, boundary layers) are published.
- **SC01b — done:** topology checks (self-intersection, crossing rings, hole and polygon nesting) for both edge models; GeoJSON and map author input are rejected when defective, the packs' ten Natural Earth defects are recorded and guarded in CI ([report](Reports/SC01b-topology.md)).
- **SC09 — done:** typed layer filters (ids, feature class, capital status, rank, country relation, bounds, and/or/not with three-valued logic), legend decoration, twin-hemisphere world maps, presets S03, S04, S08 and S19; boundary and disputed-boundary lines, region filter, packs rebuilt as `-r2` ([report](Reports/SC09-filters-legend-hemispheres.md)).
- **Data maps — implemented, unreleased:** one data layer per map with thirteen types, colour scales, legends and an azimuthal equidistant projection ([details](docs/data-maps.md)).
- **Next:** remaining HOLD items in the SC09 report.

Regenerate or verify the inventory with `python3 Tools/NaturalEarthInventory/inventory.py [--check]` (standard library only; fetches the pinned files from the provider's GitHub repository).

Data source: [Natural Earth](https://www.naturalearthdata.com/), public-domain source data. Source and pack receipts will carry attribution and license. Third-party notices (d3-geo algorithms, Natural Earth fixtures) are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Swift package

`Cartography` is the Swift package of this engine. Like every engine it sits above
[Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit):

```
Swift-Fonts → Swift-Typography ─┐
              Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
```

| Product | Modules | Depends on |
| --- | --- | --- |
| `CartographyCore` | `CartographyCore`, `CartographyIO` | nothing |
| `CartographyProjection` | `CartographyProjection` | `CartographyCore` |
| `CartographyNaturalEarth` | pack decoder and feature store, no data | `CartographyCore`, `CartographyIO` |
| `CartographyMap` | declarations, resolver, scene, SVG | the modules above |
| `CartographyStandard` | Natural Earth 1:50m world pack as a resource (7.9 MiB) | `CartographyNaturalEarth` |
| `CartographyDetail` | Natural Earth 1:10m world pack as a resource (42.8 MiB) | `CartographyNaturalEarth` |
| `MapDiagrams` | Swift-DiagramKit engine, language `map`, `*.map.json` ([details](docs/diagram-engine.md)) | `CartographyMap`, `CartographyStandard`, Swift-DiagramKit |
| `Cartography` | umbrella over the code modules, no data | the code modules above (no Swift-DiagramKit) |

Link one data product, or none if you bring your own geography. Each embeds only its own pack, is checked against a compiled-in size and SHA-256 on every load, and never fetches anything:

```swift
import CartographyMap
import CartographyStandard   // or CartographyDetail

let pack = try CartographyStandard.pack()          // keep it; immutable and Sendable
let spec = try Presets.expand(try MapWire.decodeRequest(requestJSON))
let svg = SVGRenderer().render(try MapResolver(pack: pack).resolve(spec))
```

The command-line tool accepts the bundled packs by name: `cartography-map render request.json --pack standard`.
