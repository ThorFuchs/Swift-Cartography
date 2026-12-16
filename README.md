# Swift-Cartography

Native, offline-first static cartography for authored documents, analytical graphics and presentations.

**Status: SC-R1 architecture proposal (2026-12-16).** This repository currently contains the design and engineering plan, not an implemented Swift package or imported data distribution.

## Architecture baseline

- [SC-R1 — Architecture](docs/architecture.md): geographic ontology (Place, GeoPath, point, feature and identity), finite geometry, native projection pipeline, layer and label composition, proposed SwiftPM boundaries, data/version contracts.
- [SC-NE-R1 — Natural Earth](docs/natural-earth.md): cultural, physical and raster theme catalog, selected scale/pack strategy, metadata and localization, identity crosswalks, source locks and update pipeline.
- [SC-R1 — Qualification and implementation plan](docs/qualification.md): staged implementation, executable gates, render specimens, LOD comparison, storage/performance measurement and release discipline.

## Core direction

Geographic semantics are independent of map projection and styling. WGS 84 reference coordinates, explicit finite geometry and provider-independent feature identity are the source domain. A native Swift projection and clipping pipeline resolves one planar drawing scene for SVG and native adapters. Natural Earth is the first offline data provider, not the domain model. The selected distribution model has two alternative SwiftPM library products: CartographyStandard (curated 1:50,000,000 vectors, recommended default) and CartographyDetail (corresponding 1:10,000,000 vectors). Both bundle data at application build time through separate resource-bearing targets and use the same engine/provider API. Both compiled datasets will be published on GitHub as immutable release assets with checksums. The nine-layer initial roster includes country polygons, populated places, land, coastlines, rivers, lakes, elevation points, airports and ports. No runtime downloader or installation UI is planned for v1. The 110m data is a reference/fixture option, not a third shipping profile; custom geography remains usable without bundled data.

Not a street navigation service, online tile engine, live GIS, geocoder or satellite imagery product. No runtime JS dependency is planned.

## Next engineering wave

SC01 finite geometry contract and SwiftPM scaffold, alongside SC03 exact read-only Natural Earth source inventory. The implementation and data locks must be qualified before API or asset release. See the [wave plan](docs/qualification.md).

Data source: [Natural Earth](https://www.naturalearthdata.com/), public-domain source data. Source and pack receipts will carry attribution and license. No third-party data or code is redistributed by this initial design.
