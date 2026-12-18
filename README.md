# Swift-Cartography

Native, offline-first static cartography for authored documents, analytical graphics and presentations.

**Status: SC-R3 architecture proposal (2026-12-16).** This repository currently contains the design and engineering plan, not an implemented Swift package or imported data distribution.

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

## Next engineering wave

SC01 finite geometry contract and SwiftPM scaffold, alongside SC03 exact read-only Natural Earth source inventory. The implementation and data locks must be qualified before API or asset release. See the [wave plan](docs/qualification.md).

Data source: [Natural Earth](https://www.naturalearthdata.com/), public-domain source data. Source and pack receipts will carry attribution and license. No third-party data or code is redistributed by this initial design.

## Swift package

`Cartography` is the Swift package of this engine. Like every engine it sits above
[Swift-DiagramKit](https://github.com/ThorFuchs/Swift-DiagramKit):

```
Swift-Fonts → Swift-Typography ─┐
              Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
```

The package is a scaffold so far; the engine code follows.
