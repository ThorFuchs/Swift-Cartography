# Swift-Cartography

Native, offline-first static cartography for authored documents, analytical graphics and presentations.

**Status: SC-R0 architecture proposal (2026-12-16).** This repository currently contains the design and engineering plan, not an implemented Swift package or imported data distribution.

## Architecture baseline

- [SC-R0 — Architecture](docs/architecture.md): geographic ontology (Place, GeoPath, point, feature and identity), finite geometry, native projection pipeline, layer and label composition, proposed SwiftPM boundaries, data/version contracts.
- [SC-NE-R0 — Natural Earth](docs/natural-earth.md): cultural, physical and raster theme catalog, selected scale/pack strategy, metadata and localization, identity crosswalks, source locks and update pipeline.
- [SC-R0 — Qualification and implementation plan](docs/qualification.md): staged implementation, executable gates, render specimens, LOD comparison, storage/performance measurement and release discipline.

## Core direction

Geographic semantics are independent of map projection and styling. WGS 84 reference coordinates, explicit finite geometry and provider-independent feature identity are the source domain. A native Swift projection and clipping pipeline resolves one planar drawing scene for SVG and native adapters. Natural Earth is the first offline data provider, not the domain model. The intended default data profile is a curated 1:50m Standard pack, with a small 1:110m Essentials alternative and separately installed 1:10m Detail only where proven useful. Consumer applications own acquisition UX; rendering does not start network requests.

Not a street navigation service, online tile engine, live GIS, geocoder or satellite imagery product. No runtime JS dependency is planned.

## Next engineering wave

SC01 finite geometry contract and SwiftPM scaffold, alongside SC03 exact read-only Natural Earth source inventory. The implementation and data locks must be qualified before API or asset release. See the [wave plan](docs/qualification.md).

Data source: [Natural Earth](https://www.naturalearthdata.com/), public-domain source data. Source and pack receipts will carry attribution and license. No third-party data or code is redistributed by this initial design.
