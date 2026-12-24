# SC-R3 — Native cartography architecture

Date: 2026-12-16. Status: architecture proposal with user-selected distribution model (SC-R1) and pure-cartography specimen policy (SC-R2), extended with the SC-R3 [declarative input contract](declarations.md), not implementation or production admission. The remaining decisions are a scoped working baseline for review. Illustrative type/module names do not commit a public Swift API.

## 1. Product and ownership

Swift-Cartography is an offline-first, native, static cartography engine for authored documents, analytical graphics and presentations: locator maps, political/reference and physical vector maps, country silhouettes, geographic gazetteers, arbitrary layer-selectable windows, supplied point/path geometry, regional insets and orthographic globes. Analytical data-on-geography encoding (choropleth, proportional symbols, flow, heatmap, cartogram) belongs to consuming diagram engines; see [SC-R2 specimens and the ownership contract](specimens.md). It is not a street map, navigation, geocoding or routing service, online tile engine, satellite imagery product, full GIS or 3D terrain engine. The same resolved scene serves SVG and native drawing/export adapters. No mandatory JavaScript, network or Apple-specific map service.

| Decision | Working baseline |
| --- | --- |
| SC-D01 | Geographic values on the WGS 84 reference ellipsoid; projection belongs to presentation. |
| SC-D02 | Place denotes areal extent; point and path geometry remain distinct. |
| SC-D03 | Geographic extent, entity identity, observation, representation and presentation are separate. |
| SC-D04 | Native Swift projection/stream kernel, pinned D3-Geo differential reference, no runtime JS. |
| SC-D05 | Bounded finite geometry profile; no claim of general exact geographic region algebra. |
| SC-D06 | Versioned provider-independent feature catalog with explicit provenance and worldview. |
| SC-D07 | User-selected: two application-build-selected products, permanently bundling the curated Natural Earth 50m Standard or 10m Detail dataset. |
| SC-D08 | Explicit name/locale resolution and deterministic label placement. |
| SC-D09 | One typed resolved planar scene; SVG/native adapters do not reproject. |
| SC-D10 | Immutable snapshots and deterministic ingestion/update; no mutable live data during rendering. |
| SC-D11 | User-selected: the consuming application chooses the geographic resource product at build/integration time. No runtime acquisition, installation dialog or automatic data download in v1. |
| SC-D12 | Versioned executable qualification before API/data-format stabilization. |
| SC-D13 | Lifted by the owner on 2026-12-23. Originally: pure cartography, with observations and analytical encodings/legends owned by consuming engines. Now one optional data layer per map draws author-stated observations with their legend ([data maps](data-maps.md)); no lookup, estimation or external joins. Other engines can still reuse the transform, IDs, projected geometry and scene. |
| SC-D14 | Subject, frame/extent, projection, layers, style, labeling and layout are independent axes; versioned specimen presets supply sensible combinations and capability/suitability guidance. |
| SC-D15 | One typed MapSpec, generated from either a sparse preset-based MapRequest or a full explicit declaration. Geographic datasets are separately bound immutable inputs; normalized role-based layers, tagged projection/extent types and bounded geographic predicates, not observation bindings or arbitrary expressions. Persist effective choices and receipts. |

## 2. Ontology and finite geometry

Preserve the conceptual foundation of Place as extent on the Earth reference surface. It includes empty and whole-Earth values, islands, disconnected areas and author-defined regions. Mathematical regular-closed regions provide a useful target for area algebra, but not every such region is finitely representable. Admit an explicit finite profile rather than assuming general set algebra.

| Type | Meaning and contract |
| --- | --- |
| Longitude, Latitude, GeoCoordinate | Finite typed geodetic angles; WGS 84. Latitude in [-90,90]; normalized longitude with documented seam/pole conventions. GeoJSON adapter uses lon,lat axis order. |
| GeoPoint | Zero-dimensional coordinate; neither a city, symbol nor area. |
| GeoPath | Ordered finite open/closed path; declared edge interpolation. Not a filled region by itself. |
| GeoRing | Closed path with explicit shell/hole role and validated, bounded geometry. |
| GeoPolygon | Shell and zero or more holes; interior side explicitly defined, including pole/large-region cases. |
| Place | Empty, Earth or qualified polygon/multipolygon areal extent; no names, codes, color, projection or implicit point radius. |
| GeoGeometry | Point, multipoint, path, multipath, place or bounded geometry collection. |
| GeoBounds | Empty/full-longitude cases, antimeridian-aware longitude span and latitude interval. |
| GeoFeature | Stable scoped ID, kind, names, external IDs, relations, attributes, geometry variants and provenance. |
| LabelAnchor | Cartographic point, line or area candidate with provenance, rank and optional constraints. Not a second source of identity or true centroid. |

Missing geometry, Empty Place, clipped-away geometry, empty viewport and unsupported geometry are different states. Use finite Double coordinates initially; reject nonfinite/invalid values and unadmitted combinations. Bound feature/vertex counts, nesting, memory and work. Ring roles are not inferred from screen winding. Normalize source conventions at codec boundaries, preserve explicit interior and complement semantics, never silently select the smaller area.

A point or path can be promoted explicitly to a Place by a physical disk or corridor constructor with stated radius, metric model and numerical error profile. Do not invent a physical radius on import: a point dataset representing a city or airport does not establish a footprint. Drawn marker size belongs to display style, not geographic extent. Buffer constructors require a separately qualified metric capability.

Distinguish geodetic coordinates on an ellipsoid from a declared spherical computation model. Spherical mapping of latitude/longitude is useful for cartographic projection; it is not ellipsoidal metric accuracy. Optional elevations belong to geographic metadata with units/datum as known, not to surface topology. Future ellipsoidal distances/areas need a qualified metric implementation.

Edge policy is part of geometry semantics: imported coordinate-linear segments, spherical great-circle segments, later ellipsoidal geodesics. No silent reinterpretation; antipodal great-circle ambiguity needs explicit route or diagnostic. RFC 7946 uses geographic coordinates and coordinate-linear interpolation, recommended antimeridian cutting and its own winding convention. D3 spherical geometry uses great-circle arcs and different winding. Codecs explicitly handle seam stitching/cutting, winding, holes and edge policy. Source coordinates must not be blindly passed into a D3-shaped API.

Structural equality and representation identity are not represented-region equality. Stable feature IDs, not polygon hashes or names, are join keys. Do not promise Place as Hashable or general exact area equality. Regularized Boolean algebra, contact versus overlap, buffers, containment and metric operations require bounded algorithm and accuracy contracts; never infer geographic predicates from projected paths. Reject or audibly record bounded geometry repair; report before/after counts and displacement/topology evidence. Antimeridian, poles, islands, enclaves, shared boundaries and Antarctica are first-class fixtures.

## 3. Named geographic entities and identity

GeoFeature is a semantic catalog entity. Geometry can differ by detail, release and worldview without changing identity when an explicit crosswalk supports continuity. Not every entity has geometry in every pack. FeatureKind is extensible: sovereign entity, admin0 country/map unit, admin1/admin2 subdivisions, disputed area, boundary, populated place (capital status separately), airport, port, road/rail, river, lake/reservoir, sea/ocean, island, mountain/peak, physical region, ice, reef and additional classified types. Preserve source-specific feature classification when normalized type is unknown. A named range label does not prove a surveyed range boundary.

Use typed namespaced identifiers: ISO 3166-1 alpha2/alpha3/numeric, ISO 3166-2 where present, Natural Earth ID, administrative codes, Wikidata QID, GeoNames, airport IATA/ICAO where present, user/external IDs. No assumption that any identifier is universal, unique across types, or unchanged between releases. Do not collapse sovereignty, countries, map units, subdivisions and ISO codes into one country enum. Normalize known sentinels per field; keep original values in audit records. Names are search keys, not identity. A missing/ambiguous lookup is explicit, never a guess.

FeatureID is a persistent catalog identifier scoped by provider and feature kind; audited alias/crosswalk tables link source records and releases. Distinguish logical FeatureID from SourceFeatureRef(dataset, release, layer, record key) and GeometryVariantID(detail, worldview, revision). Stable link across releases/scales only after validated reconciliation; merges/splits/tombstones explicit. Relations are typed and sourced (admin parent, sovereign association, related label); not inferred blindly from overlap.

Catalog identifier resolution exposes resolved, ambiguous, missing and out-of-scope cases. Consumer diagram engines own external observation joins, missing-value handling (including missing vs zero), scales, visual encodings and analytical legends. They can reuse geographic lookup, a read-only resolved transform/clip context, projected geometry/anchors with feature IDs and immutable scene primitives; no GeoObservation model or statistical join in the cartographic core.

## 4. Cartographic pipeline

```text
Provider snapshot / user geography / explicit resolved presentation overlays
 -> qualify geometry, feature IDs, relations and attributes
 -> select layers, detail, coverage and worldview
 -> resolve extent, projection and explicit frame
 -> stream geometry with its edge policy
 -> geographic rotation / seam handling / preclipping
 -> adaptive projection and planar clipping
 -> typed planar paths / fills / symbols
 -> resolve localized label candidates and measure
 -> deterministic label placement, styling, legends
 -> immutable resolved scene
 -> SVG / native drawing adapter
```

A projection is a value with kind, parameters, center/orientation, datum/computation profile, fitting rule, clipping and output tolerance. Never mutate input features. All layers share transform and axis convention. Fit consumes a declared region/layer set, finite frame and padding; labels do not silently change fit. Respect aspect ratio, diagnose degenerate/empty fits. Singularities and undefined inverse coordinates are diagnostics. Path projection uses adaptive resampling in output units and bounded recursion/subdivision. Clip across seam/horizon before planar viewport clipping; polygon clipping preserves holes and disconnected components. Apply fill rules and stroke ownership consistently; use shared boundary geometry where needed to prevent cracks or double strokes.

Initial projection profiles:
- Equirectangular (debug/simple world); Equal Earth (equal-area world reference and consumer base); Natural Earth 1 (reference atlas); Mercator (explicit latitude cut; not default for global comparison).
- Orthographic (hemisphere and globe inset).
- Albers equal-area conic and Lambert conformal conic (regional reference); azimuthal equidistant (distance-centered illustration, spherical profile).
- Later: stereographic polar, transverse Mercator and additional projections only against fixtures/consumer need; no arbitrary EPSG registry in v1.

Implement in native Swift. Pinned D3-Geo is a differential reference for overlapping spherical profiles, alongside independent known points/limits and inverse checks. A mismatch outside the same edge/model convention is not a native regression. Reference dependencies are not production dependencies. If source code is reused, review license and notices first.

Map extent is independent of viewport. Select detail using projected visual error, coverage, frame dimensions and output type, not a web-map zoom number alone. Use Natural Earth generalizations as alternatives; never stitch different levels within one shared-boundary layer unless seams are verified. No enlarging coarse maps and claiming new precision. For SVG/print use requested output size and declared tolerance. LOD comparison uses feature retention, seam quality, geometry error and resource budget. Regional or large-format export may justify higher detail; arbitrary magnification does not.

## 5. Composition and labels

[SC-R3 declaration contract](declarations.md) specifies MapRequest, MapSpec, geographic dataset roles and input bindings, tagged subject/extent/projection types, ordered layers, geographic filters, style, label, decoration and inset values. Preset expansion and full declarations use the same typed resolver; native and wire inputs must converge. MapSpec is an immutable expanded author-facing description: subject selection, focus/context policy, frame, projection, extent, layer selection/filter/order, explicit locale, worldview, style tokens, label policy, cartographic legend, annotations/insets and detail policy. A SpecimenPreset expands to an editable MapSpec; it is not an alternate renderer or rigid subclass. Resolve required capabilities and distinguish invalid projection/extent from merely unsuitable combinations. Persist resolved choices. See the [SC-R2 specimen catalog and projection suitability matrix](specimens.md). MapTheme owns fill/stroke, typography, symbol shapes and palette; no dataset-specific paint in geometry. Layers: land/water/coast, political areas and boundaries, hydrography, optional transport, author overlays, labels, graticules and decorations. Generate graticules from declared intervals; geographic lines such as the International Date Line are distinct geographic content, not merely a meridian.

Initial archetypes: locator globe, country outline/context, political/reference world or region, arbitrary map window, physical vector reference, cities/capitals/airports/ports/peaks gazetteers, hydrography, geographic grid and regional inset. Natural Earth geographic classes/ranks support selection and intrinsic symbol hierarchy; political MAPCOLOR classes are indices for qualitative palette assignment, not data measures. A displayed route is supplied geometry or explicit geodesic illustration, not a computed travel route or a flow diagram. Reference legends, titles, scale indicator (local distortion aware; otherwise omit/diagnose), and north indicators belong to map composition. No scale bar or north arrow implying false uniform scale/orientation.

NameSet retains original, localized, alternate, short/formal variants, source provenance and optional language/script. Canonicalize language identifiers using BCP 47. Map source NAME_ZH and NAME_ZHT intentionally to zh-Hans and zh-Hant where supported, preserve raw tags and avoid script assumptions for absent values. Locale fallback: requested exact language/script/region -> compatible language/script variant -> explicitly configured map fallback (usually English) -> available original name -> no label. Do not machine translate automatically; do not override author names. Country-only fallback may use platform locale region names if explicitly enabled and versioned/attributed; never use that as authoritative join or worldview selector. UI strings, units and number formatting belong to consumer localization (Foundation Locale/FormatStyle where suitable).

LabelCandidate includes entity reference, anchor geometry, language-resolved text, feature class, importance, scale/zoom hints, style role and placement options. Natural Earth ranks/anchors are candidates, not universal priorities or hard pixel limits. Initial deterministic engine: project candidate; reject off-map/ineligible; measure using injected font/text metrics provider; rank by style class, importance, viewport and stable tie-break ID; collision test with symbol/label/exclusion rectangles; greedily place point labels and preferred area anchors. Use explicit metrics, padding, bidi/shaping via qualified host adapter. Optional leader lines for tiny territories; line-following curved labels after v1; approximate metrics only as named preview profile, not print qualification. Suppressed labels emit reason/coverage counts. Native/SVG consumers reuse label positions and declared font inputs; cross-platform raster text is not promised byte-identical without matching shaping/fonts.

Worldview and locale are orthogonal. Default Natural Earth de facto profile is explicitly identified as provider representation, not a claim of sovereignty or legal recognition. Preserve disputed classifications; never silently hide disputes or derive political worldview from language. Alternate POV profiles are explicit data variants, qualified against matching geometry/boundary/label policy; no mixed-worldview layer sets unless expressly marked. Historical snapshots do not imply historical boundaries beyond documented source validity.

## 6. Proposed SwiftPM boundaries

```text
Sources/
  CartographyCore/          coordinate, geometry, feature, identifier, diagnostics
  CartographyIO/            GeoJSON, later TopoJSON adapter, codecs
  CartographyProjection/    math, stream, clipping, adaptive resampling
  CartographyCatalog/       snapshot/query, aliases, names, LOD, provider contracts
  CartographyNaturalEarth/  shared data decoder, provider and pack validation
  CartographyStandard/      50m resource bundle + thin provider entry point
  CartographyDetail/        10m resource bundle + thin provider entry point
  CartographyRendering/     MapRequest/MapSpec, preset expansion, resolved scene, labels, theme, composition
  CartographySVG/           typed SVG adapter
Tools/
  NaturalEarthImport/       offline source ingestion, canonical build and audits
Tests/
  fixtures/                 pinned analytical and minimal provider examples
```

Pure Swift/Foundation where feasible; UI-free core usable on Apple platforms and Linux. Evaluate WASI separately for core/projection/render without filesystem/network assumptions; not promised until tested. No dependency on an application or Apple mapping service. Keep bundled data and rendering adapters separately selectable; clients supplying geography need not link offline catalog. Package products/names reviewed after first executable slice. Existing vector/JSON libraries can be integrated behind small typed adapters once compatibility is qualified; no dependency added solely by draft. Immutable Sendable values where valid, read-only snapshot handles, read-only bundled data loading, cancellation and bounded resource usage. No mutable global projection/catalog state.

### 6.1 Distribution architecture (SC-R1 decision)

Use one Swift package and one shared engine implementation. Expose two library products backed by distinct resource-bearing targets; this is a SwiftPM product/dependency selection, not two forks or compiler defines. A data-free engine product remains available. Illustrative target/product names:

| Product | Resource target | Dataset |
| --- | --- | --- |
| CartographyCore | None | Author-supplied geometry only |
| CartographyStandard (recommended) | CartographyStandard | Selected 1:50,000,000 world vectors |
| CartographyDetail | CartographyDetail | Corresponding 1:10,000,000 world vectors |

Both resource targets depend on the same CartographyNaturalEarth decoder and engine/catalog/rendering modules as needed. Neither resource target depends on the other. The resource-bearing targets own their respective SwiftPM resources and use Bundle.module internally; consumers use the same provider protocol and MapSpec API regardless of chosen product. Resource lookup/manifest validation is encapsulated in the owning target. Use target-scoped resources (.copy for canonical data/manifests as appropriate); no network fetch in Package.swift, a build plugin, or a render path. Pin exact release files in the tagged source tree (compact approved compiled packs and manifests, not raw GIS archives) so normal SwiftPM source resolution can build offline after checkout. Also publish both immutable compiled datasets as separately named GitHub release assets with checksums.

An integrator selects exactly one data product in normal use. Selecting both is possible but intentional and not the default; no hidden transitive dependency on the other dataset. The source checkout may contain both; the installed application must contain only the selected bundle, verified by real consumer builds. Avoid separate repositories, duplicated code and dynamic data installers in v1. If checkout size later warrants a split, evaluate separate resource packages without changing the domain API. Source-compatibility and bundle isolation are qualification gates, not assumed behavior across all build systems.

The initial fixed feature roster for both profiles is country polygons, populated places (full name/ID metadata), land, coastlines, rivers/lake centerlines, lakes/reservoirs, elevation points, airports and ports. Necessary small companion layers (e.g. classified international borders, tiny-country anchors) are eligible only after source/coherence review. Other catalog themes remain candidates, not an unrestricted bundle. 110m remains a source/reference fixture, not a third shipping data product. Rendering can still thin/simplify its selected geometry for small outputs; it does not switch provider resolution or fetch missing data.

References: [SwiftPM products](https://docs.swift.org/latest/documentation/packagedescription/product/), [SwiftPM targets and resources](https://docs.swift.org/latest/documentation/packagedescription/target/).

## 7. Data policy and versioning

Natural Earth is first source, not a hardcoded model. Use original releases as pinned importer inputs; runtime reads canonical compact versioned packs rather than parsing complete shapefile/GeoPackage archives. Core accepts user GeoJSON through explicit qualification. Start with a simple deterministic lossless coordinate/property codec and indexed blocks, measure before adopting topology/quantization or SQLite. Quantization/simplification must declare error and topology tests; shared arcs are a promising optimization, not a v1 promise. Never persist Swift object layout or assume endianness. Import tools can use pinned geospatial tooling; runtime must not require GDAL, Python or JS.

Data products: Standard (50m, recommended default) and Detail (10m, alternate build-selected product) carry matching curated layer roles and the same schema; both ship fully offline. Airports and ports are baseline layers in both. 110m is reference/test input only. No blanket import of all upstream themes into apps. Support code-only package. Preserve attribution and data license in every pack/receipt.

A pack is immutable: schema version, provider/release, per-layer revision, detail, coverage, worldview, required dependencies, content hashes, sizes, bounds, counts, source/license/provenance, build tool version, geometry/field profile. Build and release verification checks source-lock provenance, pack bytes, limits, schema and integrity against the trusted pinned manifest. At runtime the owning resource target opens its bundled snapshot read-only and validates the expected format; missing/incompatible data is a typed diagnostic, not silent fallback or download. No installation, downloader, progress dialog, storage management, or remote pack registry in v1. An app needing a different profile releases a new build using the other product. Custom user geography remains a separate provider boundary.

Updates are release engineering: poll upstream announcements manually or by read-only maintenance CI check; propose changes as reviewed source-lock diffs. Per-layer versions differ from umbrella releases. Fetch exact source artifacts, verify and retain receipts; compile deterministically, compare schema/counts/IDs/geometry/name coverage and representative render changes, approve both profile snapshots, publish immutable manifests/assets and update pinned tagged resources, permit rollback via version pinning. Library code, data snapshot and codec schema versions independent. No auto-rewrite of old documents: reproducible render records exact data pack IDs/checksums, projection parameters, theme, viewport, locale, font profile and renderer version.

## 8. Success and non-goals

First acceptance: offline world reference map, regional reference/window, country silhouette/locator and point/path overlay, all using one domain/stream pipeline; globe and other specimens extend the same pipeline. Verify an externally styled overlay interoperates using the same projected geometry/anchors without introducing statistical encoding. Demonstrate localized labels, both resource products, high-detail benefit, deterministic SVG and explicit diagnostics. Baseline size and performance budgets are provisional until measured. No production readiness, external numerical guarantee, data redistribution package, compiler build or executed test is claimed by this document.

Public references: [Natural Earth downloads](https://www.naturalearthdata.com/downloads/), [upstream releases](https://github.com/nvkelso/natural-earth-vector/releases), [GeoJSON RFC 7946](https://www.rfc-editor.org/rfc/rfc7946), [D3-Geo geometry conventions](https://d3js.org/d3-geo).
