# Swift-Cartography

Native, offline-first static cartography for authored documents, analytical graphics and presentations.

**Status (2026-12-19): SC01 domain and SC03 source inventory implemented.** The Swift package has the geographic domain (`CartographyCore`) and a strict GeoJSON adapter (`CartographyIO`); the nine-layer Natural Earth roster is pinned and audited at 50m and 10m. No projection, data pack or rendering yet. Evidence: [SC01 report](Reports/SC01-domain.md), [SC03 inventory](Reports/SC03-natural-earth-inventory.md).

## Architecture baseline

- [SC-R3 — Architecture](docs/architecture.md): geographic ontology (Place, GeoPath, point, feature and identity), finite geometry, native projection pipeline, layer and label composition, proposed SwiftPM boundaries, data/version contracts.
- [SC-NE-R2 — Natural Earth](docs/natural-earth.md): cultural, physical and raster theme catalog, selected scale/pack strategy, metadata and localization, identity crosswalks, source locks and update pipeline.
- [SC-R3 — Qualification and implementation plan](docs/qualification.md): staged implementation, executable gates, render specimens, LOD comparison, storage/performance measurement and release discipline.

- [SC-R2 — Cartographic specimens and projection policy](docs/specimens.md): 27 proposed pure-vector map recipes, capability gates, projective suitability, semantic styling, cartographic palette and diagram-engine boundary.

- [SC-R3 — Declarative cartography surface](docs/declarations.md): typed geographic input, MapRequest/MapSpec, explicit preset and full declaration forms, geographic filters, projection/style/label properties, deterministic resolution.
- [SC-R3 declaration examples](Examples/MapDeclarations/SC-R3.json): fifteen illustrative preset, explicit, inset and author-input examples (not executable fixtures yet).

## Core direction

Geographic semantics are independent of map projection and styling. WGS 84 reference coordinates, explicit finite geometry and provider-independent feature identity are the source domain. A native Swift projection and clipping pipeline resolves one planar drawing scene for SVG and native adapters. Natural Earth is the first offline data provider, not the domain model. The selected distribution model has two alternative SwiftPM library products: CartographyStandard (curated 1:50,000,000 vectors, recommended default) and CartographyDetail (corresponding 1:10,000,000 vectors). Both bundle data at application build time through separate resource-bearing targets and use the same engine/provider API. Both compiled datasets will be published on GitHub as immutable release assets with checksums. The nine-layer initial roster includes country polygons, populated places, land, coastlines, rivers, lakes, elevation points, airports and ports. No runtime downloader or installation UI is planned for v1. The 110m data is a reference/fixture option, not a third shipping profile; custom geography remains usable without bundled data.

Pure cartography: political/reference and physical vector maps, country silhouettes/locators, feature gazetteers, arbitrary layer-selectable windows, geographic grids and insets. Analytical observation joins and data-driven map encodings (including choropleths, proportional-symbol and flow diagrams) belong to consuming diagram engines that can reuse the same projection, feature IDs and scene. Not a street navigation service, online tile engine, live GIS, geocoder, terrain renderer or satellite imagery product. No runtime JS dependency is planned.

## Engineering waves

- **SC01 — done:** typed coordinates, finite geometry with explicit edge models, seam/pole-aware bounds, diagnostics, GeoJSON adapter ([report](Reports/SC01-domain.md)).
- **SC03 — inventory done, admission open:** [source lock](Data/SourceLocks/natural-earth.json) (Natural Earth v5.1.2, 18 layers, SHA-256), [per-layer schemas and geometry audit](Data/SourceInventory/), [50m/10m identity audit](Data/SourceInventory/crosswalk.json). Field maps and dispositions of the findings come next.
- **Next:** SC02 projection kernel, then SC04 offline packs. See the [wave plan](docs/qualification.md).

Regenerate or verify the inventory with `python3 Tools/NaturalEarthInventory/inventory.py [--check]` (standard library only; fetches the pinned files from the provider's GitHub repository).

Data source: [Natural Earth](https://www.naturalearthdata.com/), public-domain source data. Source and pack receipts will carry attribution and license. No third-party data or code is redistributed by this initial design.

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
| `Cartography` | umbrella, re-exports both | Swift-DiagramKit |
