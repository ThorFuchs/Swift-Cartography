# SC-NE-R2 — Natural Earth source catalog and admission policy

Date: 2026-12-16. Status: user-selected initial roster and build-time distribution model; remaining theme catalog is a proposal, not downloaded/parsed source artifacts or a released pack. Scope is the official Natural Earth cultural, physical and raster theme catalog, not a row-by-row inventory of every archived variant. Layer names below are logical families; the importer must inventory exact filenames, DBF fields, types, CRS, row counts, nulls and hashes before locking them.

## 1. Source and scale

[Natural Earth](https://www.naturalearthdata.com/downloads/) distributes public-domain vector and raster cartography at 1:110m, 1:50m and 1:10m. These denote representative map scales of 1:110,000,000, 1:50,000,000 and 1:10,000,000, not positional accuracy, meters per pixel or a dynamic tile zoom. The most detailed source is still generalized regional/world cartography, not cadastral or street geometry.

The latest listed vector release at review is [v5.1.2](https://github.com/nvkelso/natural-earth-vector/releases/tag/v5.1.2); individual themes can have earlier versions. For example, country polygons 5.1.1 and populated places 5.1.2. Lock actual layer revisions and source artifacts, not merely the umbrella tag. [Public-domain license](https://github.com/nvkelso/natural-earth-vector/blob/master/LICENSE.md). Carry credit "Made with Natural Earth" plus release/source URLs and license despite attribution not being mandatory.

Published upstream archive sizes (decimal units as advertised, NOT measured runtime or installed pack sizes):

| Scale | All cultural | All physical | Total vector theme archives |
| --- | ---: | ---: | ---: |
| 110m | 1.4 MB | 3.27 MB | ~4.67 MB |
| 50m | 10.62 MB | 7.25 MB | ~17.87 MB |
| 10m | 372.69 MB | 49.99 MB | ~422.68 MB |

Official download overview also lists all-vector SHP 576 MB, SQLite 423 MB and GeoPackage 436 MB archives; these are not our intended application footprint. They include alternate variants, large road layers and other unused data.

## 2. Curated layer matrix

SC-R1 selects a fixed nine-layer baseline for both build products. See section 4 for the binding roster; the broader matrix below is an inventory of candidates, not an instruction to bundle all S/D entries. Legend: **B** baseline for selected build profile; **E** 110m reference/test candidate only; **S** possible 50m supplement; **D** possible 10m supplement; **O** specialist/deferred; **G** generate locally; **H** hold/not planned for first release. Availability and exact field/feature coverage require source admission; no mixing scales inside a shared-boundary layer. 110m is not a shipping profile.

| Logical family | Geometry / role | 110m | 50m | 10m | Decision and reason |
| --- | --- | --- | --- | --- | --- |
| Land | Area, physical base | E | B | B | Essential; keep islands and holes. |
| Ocean | Area, optional fill/clip | E candidate | S candidate | D candidate | Prefer background where equivalent; keep only if land/ocean semantics or mask requires it. |
| Coastline | Path, coastal stroke | E | B | B | Shared edge, avoid double stroke; evaluate derivation vs independent source. |
| Admin0 countries | Area, political/reference | E | B | B | Baseline cartographic country/map entities. |
| Admin0 sovereignty | Area + semantic relationship | Catalog | Catalog | O | Not equivalent to countries; import identity crosswalk first, geometry only for sovereignty map need. |
| Admin0 map units/subunits | Area + label alternatives | Catalog where present | Catalog where present | O | Overseas territories, subdivisions of map identity; explicit alternate geometry only. |
| Admin0 scale-rank variants | Area | H | H | H | Redundant until rank data cannot be recovered from primary/metadata. |
| Admin0 polygons without boundary lakes | Area | Alternative | Alternative | Alternative | Pick one coherent fill/boundary/lake composition; do not bundle both indiscriminately. |
| Admin0 land boundary lines | Path | E | S | D | Preserve disputed/boundary classes and coherent worldview. |
| Map-unit, maritime indicators and Pacific groupings | Path | O where present | O where present | O | For atlas-specific map purpose; not ordinary country borders. |
| Disputed/breakaway polygons and boundary lines | Area/path | Policy | Policy where present | D/O | Preserve available dispute semantics; separate polygons as needed, avoid duplicate fill. Qualify explicit viewpoint. |
| Antarctic claims and claim-limit lines | Area/path | H | H | O | Only explicit claim map; never default sovereignty fill. |
| Tiny country points and label support | Point/anchor | E | S | D | Important for small island states; no fictitious area. |
| Admin1 states/provinces | Area/path | E candidate | S | D | Relevant regional detail; lower scales incomplete/generalized; qualify coverage, no promise of global full subnational data. |
| Admin2 counties | Area/path | H | H | O/H | 10m published coverage limited to US; not a global admin2 catalog. |
| Populated places (full) | Point + names, ranks, IDs | E | B | B | Full source field set for import; curated runtime properties. Avoid relying on simple variant for localization. |
| Airports | Point, transport | — | B | B | Fixed baseline; travel/flight-map authors; not operational airport database. |
| Ports | Point, transport | — | B | B | Fixed baseline; shipping maps; nonexhaustive. |
| Roads and railroads | Path | — | — | O/H | Large, generalization and coverage vary; only on demonstrated transport-map requirement, not navigation. |
| Urban areas | Area | — | O | O | Optional settlement morphology; not city admin boundaries. |
| Parks and protected land | Area/path/point | — | — | O/H | Published theme US national parks, not global attractions/POIs. |
| Time zones | Area + properties | — | — | O/H | Map visualization only; source is not authoritative tzdb rules or current time calculation. |
| Cultural building blocks | Label points, seams | — | — | D candidate | Admin0/1 anchors and seams where needed; admin2 held with corresponding layer. |
| Rivers/lake centerlines | Path | E | B | B | Select ranked/tapering alternative only when it improves symbol hierarchy; separate regional supplements. |
| Lakes/reservoirs | Area | E | B | B | Main hydrographic layer; maintain coherence with country polygon variants. |
| Historic/pluvial lakes | Area | H | O/H | O/H | Historical/specialist thematic only, no mix with current map by default. |
| Regional hydrology supplements | Area/path | — | — | O | Separate Australia, Europe, North America as applicable; dedupe overlaps. |
| Geographic region label areas | Label-support area | E candidate | S | D | Physical/landform names; may be indicative label extents rather than legal/surveyed areas. |
| Geographic region label points | Point/label | E | S | D | Named physical features and selected natural landmarks. |
| Elevation points | Point + elevation | E candidate | B | B | Named peaks/elevation labels; not DEM or all mountains. |
| Marine areas | Area/label | E candidate | S | D | Ocean/sea names; optional anchor derivation; not maritime legal boundaries. |
| Minor islands/coastline | Area/path | — | — | D candidate | Regional/island views; demonstrate retained features. |
| Reefs | Area | — | — | O | Specialist physical/nautical illustration; not navigational chart. |
| Playas | Area | — | O | O | Specialist dry-region physical map. |
| Glaciated areas | Area | E | S | D | Physical map option, modest archive sizes. |
| Antarctic ice shelves/edges | Area/path | H where unavailable | S candidate | D | Physical map; explicit ice vs coast semantics. |
| Bathymetry bands | Area | — | — | O/H | Optional depth thematic map only; sizable and not navigational. |
| Geographic lines | Path | E | S | D | International Date Line needs provider data; equator/tropics/polar circles may be generated with explicit parameters. |
| Graticules / world bbox | Generated path | G | G | G | No need to store multiple interval archives. |
| Physical building blocks | Label points/seams | — | — | D candidate | Add only necessary labels/seam data. |
| Raster land cover / shaded relief / hypsometric / bathymetric | Raster | — | H | H | Potential future optional raster module; no base bundle, no raster renderer promise. |

"Catalog" means normalize relevant identity/properties but do not necessarily ship duplicate geometry. "Policy" means select proper source classification plus any available required companion layer; not a claim that identical disputed polygon files exist at all scales. A dash indicates not a listed theme for that scale in the reviewed category catalog, subject to exact artifact inventory. Select alternative files only after feature/schema audit. No source artifact has yet been admitted.

### Selected size anchors

These published archive sizes justify starting at 50m; numbers are independent compressed archives, not an estimate of resulting binary size or resident memory.

| Layer | 110m | 50m | 10m |
| --- | ---: | ---: | ---: |
| Countries | 210.08 KB | 781.78 KB | 4.7 MB |
| Populated places (full) | 123.62 KB | 540.67 KB | 2.68 MB |
| Land | 68.07 KB | 446.47 KB | 3.12 MB |
| Coastline | 83.35 KB | 445.25 KB | 2.93 MB |
| Ocean | 65.88 KB | 450.92 KB | 3.04 MB |
| Rivers, standard | 30.16 KB | 492.63 KB | 1.98 MB |
| Lakes, standard | 23.07 KB | 246.69 KB | 2.24 MB |
| Physical region label areas | 727.77 KB | 1.55 MB | 1.94 MB |
| Physical region label points | 11.25 KB | 76.97 KB | 85.32 KB |
| Elevation points | 16.12 KB | 53.77 KB | 234.52 KB |
| Marine areas | 319.92 KB | 684.19 KB | 918.51 KB |
| Airports | — | 24.55 KB | 283.96 KB |
| Ports | — | 13.45 KB | 50.61 KB |

At 10m the primary admin1 polygon file is 14.22 MB, its boundary lines 5.72 MB; road 8.66 MB, rail 14.42 MB, urban areas 12.49 MB, complete bathymetry 14.86 MB. Regional road supplements and alternate POV files can multiply this. Avoid unconditional redistribution.

## 3. Metadata mapping and source schema audit

Natural Earth publishes vector layers with attributes, not just paths. The following field names are evidence from the source release documentation and representative schema mirrors. Exact casing, presence, type, sentinel and coverage are NOT yet asserted for every archive/scale. Pin and inspect actual original artifacts before any typed mapping is admitted. Preserve raw field names/types and values in importer audit; curated runtime values are a documented projection of the source.

| Layer / field family | Observed/expected source attributes | Normalized runtime mapping and caveat |
| --- | --- | --- |
| Admin0 | NE_ID, WIKIDATAID, ISO_A2, ISO_A3, ISO_N3, ADM0_A3, SOV_A3, GU_A3, SU_A3, ADMIN, SOVEREIGNT, GEOUNIT, SUBUNIT, TYPE | Namespaced IDs, distinct entity kinds/relations; ISO values may be missing, special or ambiguous. Do not equate administrative codes to ISO. |
| Admin0 name | NAME, NAME_LONG, ABBREV, NAME_ALT, FORMAL_EN/FR, NAME_* | NameSet, distinct label/formal/alternate forms; no universal locale coverage. |
| Admin0 cartographic | LABEL_X/Y, LABELRANK, SCALERANK, MIN_ZOOM, MIN_LABEL, MAX_LABEL, TINY, MAPCOLOR* | LabelAnchor, source importance/hints and optional color hints. Map style owns colors. Source zooms not mandatory screen thresholds. Validate coordinates. |
| Admin0 political | FCLASS_*, ADM0_A3_*, BRK_*, notes | Worldview/claim/boundary classification, source lineage; never flatten into one boolean recognized-state field. |
| Admin1 | name/alternate names, source admin identifiers, parent admin0 codes, candidate ISO_3166_2, ranks/anchors | Typed subdivision and parent relations, normalize only validated fields. Check coverage and ambiguity at every scale. |
| Populated places | NE_ID, WIKIDATAID, GEONAMESID (schema-dependent), WOF_ID, NAME, NAMEASCII, NAMEALT, NAME_*, ADM0_A3, ISO_A2, ADM1NAME | Point geometry, name set, explicit parent relationships and optional crosswalk IDs. Not city area. |
| Populated places importance | ADM0CAP, CAPIN, CAPALT, WORLDCITY, MEGACITY, FEATURECLA, SCALERANK, LABELRANK, NATSCALE, MIN_ZOOM, POP_MAX/MIN, RANK_MAX/MIN | Capital flags/class, ranks, population estimates with definitions/source vintage as known. Do not treat POP_MAX as official current municipality population or silently mix with POP_MIN. |
| Airports | name, abbrev, type, location, iata_code, gps_code, scalerank, natlscale | Airport point, optional IATA (three-letter validated where present), GPS code kept in its own namespace; expose ICAO only after verifying that code is an ICAO identifier, not by assuming GPS code always is. No operational authority. |
| Ports | name, featurecla, scalerank, natlscale, source-specific fields | Port point and label; no assumed UN/LOCODE coverage. |
| Physical region labels | name, name_alt, featurecla, scalerank, geometry, other fields per layer | Named physical feature or label support geometry, preserve role. |
| Elevation points | name, name_alt, elevation, featurecla, scalerank, optional nation fields | Point and optional elevation with known source units/datum; no invented translations. |
| Hydrography and marine | name/alternate/localized fields as present, featurecla, ranks; river tapering fields where present | River path, lake area, marine region/anchor, hydrologic classification and hints. Do not infer flow, topology, legal jurisdiction or river discharge from draw width. |
| Other transport/physical | source-specific class, rank, optional name and measurements | Generic typed attribute bag; normalize only audited semantics, preserve unsupported attributes in importer evidence. |

Population and GDP estimates in the country data are not an authoritative current statistics feed. Keep optional attributes with dates/units/definitions where needed for geographic catalogue semantics and rank/selection. External data joins, statistical scales and encodings belong to consuming diagram engines; no arbitrary observation types in the cartographic core. Exclude bulk historical/forecast and redundant convenience fields from runtime absent a demonstrated geographic or interoperability need. Preserve them in source inputs; report projection loss explicitly.

The release history says name localization was expanded to 26 languages, including separate simplified and traditional Chinese. Example NAME_DE/EN/FR/ES/AR/JA and NAME_ZH/ZHT. Availability varies by layer and feature; audit per-language coverage. Names of geographical features are not UI strings. Preserve original names, explicitly requested locale then compatible language/script then configured fallback, then original. User labels may override. Distinguish aliases from transliteration and localization. Foundation Locale can support optional ISO territory-name fallback and UI formatting, not city/river/peak translation or political viewpoint. Store BCP 47 language tags; never use system locale to choose boundaries. Ensure Unicode NFC for search where appropriate, keep original bytes, do not erase diacritics in displayed names; case/diacritic folded aliases only as secondary search keys.

A feature identity registry stores provider + kind + stable assigned key, with source IDs (NE_ID, Wikidata etc.) as qualified crosswalks. Missing IDs/duplicates/merges/splits must be resolved or reported. No row order or name-only identity. Never automatically join airports by name or translate country name into an identifier. Label selection uses rank, viewport, chosen theme and label class; positional candidates validated separately from geometry. Use smaller-scale points/capital data as a different generalization, not silent substitute for more detailed geometry.

SC-R2 specimen-oriented admission: publish actual available feature classes/ranks, coverage and localized names for each of the nine baseline layers. Audit candidate MAPCOLOR7/8/9/13 as palette class indices, not RGB values: exact fields, sentinel/coverage, ranges, shared-edge neighbor conflicts, consistency of assignment across scale and worldview where supported. See [Natural Earth MAPCOLOR semantics](https://www.naturalearthdata.com/forums/topic/what-does-mapcolor-mean-in-ne_10m_admin_0_countries/) and the [SC-R2 specimen policy](specimens.md). Validate classified boundary and tiny-state anchor companions separately before high-quality political maps; no additional layer is bundled merely because it appears in the specimen catalog.

## 4. Selected roster and build products (SC-R1)

User decision: bundle the 50m Standard by default; offer a second compile-time 10m Detail product on GitHub. Application developers select the appropriate library/resource product; there is no user-managed runtime download in v1. Both profiles cover the world, not a series of regional downloads.

| Required layer | Standard (50m) | Detail (10m) |
| --- | --- | --- |
| Admin0 country polygons | B | B |
| Populated places (full) | B | B |
| Land | B | B |
| Coastlines | B | B |
| Rivers/lake centerlines | B | B |
| Lakes/reservoirs | B | B |
| Elevation points | B | B |
| Airports | B | B |
| Ports | B | B |
| Admin0 boundary lines on land (SC09) | B | B |
| Admin0 disputed-area boundary lines (SC09) | B | B |

SC09 adds the two boundary companions (`admin_0_boundary_lines_land`, `admin_0_boundary_lines_disputed_areas`) and admits the country groupings (`CONTINENT`, `REGION_UN`, `SUBREGION`, `REGION_WB`) for the region filter. The packs were rebuilt under new ids with the suffix `-r2`; the earlier pack ids keep their bytes.

These nine upstream compressed archives total approximately 3.05 MB at 50m and 18.22 MB at 10m using the published size anchors above (decimal units; approximate because upstream sizes are rounded). These sums exclude any additional companion layers, generated resources, codec overhead and dependencies; they are not app bundle, package checkout, uncompressed or peak-memory sizes. Source admission still must verify exact variants, files, counts, schemas and checksums. The necessary coherent admin0 boundary-line classification and tiny-country label anchors are priority companion candidates, not a general expansion of scope. Additional admin1, marine or physical labels and ice layers remain useful but are separate scope decisions after evidence; no mandatory roads, rail, bathymetry or rasters.

| Product | Contents | Distribution |
| --- | --- | --- |
| Engine / Core | Shared code; no geographical data | Optional code-only use |
| CartographyStandard | Selected 50m world layers with normalized IDs/names and ranks | Recommended default; distinct SwiftPM resource target |
| CartographyDetail | Selected 10m world equivalents; same schema and feature API | Alternate SwiftPM resource target, selected by app developer |
| 110m reference | Source/fixture if needed | Not a released data product |

Target envelopes (engineering hypotheses): Standard <= 10 MiB compressed, <= 25 MiB installed; Detail <= 30 MiB compressed before any additional layers, installed budget to be measured. Measure actual archive, install, peak decoded memory and consumer app size. Do not discard meaningful geometry/names merely to hit arbitrary budget. Revisit budgets based on evidence. Runtime store read-only, lazily load layers/blocks. Compare compact binary coordinate/property blocks and deduplicated string tables, optional spatial index. Begin with deterministic lossless codec; evaluate TopoJSON/shared arcs and quantization only with visual and topology evidence. Upstream sizes cannot predict compiled pack size.

Use full selected worldwide layer packs to avoid region cropping and seam/label ownership problems. Qualify 50m vs 10m visually and numerically at fixed output frames; Detail must prove value for supported cartographic views, but it is a planned second product rather than an optional on-demand installation feature. Consumer selects product during integration; no user-facing filtered download catalogs, network requests or installer within v1. Missing data or unsupported coverage is explicit. Both build-target resource bundles must be independently verified and published on GitHub.

## 5. Source lock and update pipeline

1. Read release announcements and upstream tag/changelog, inventory layer list and per-layer VERSION/README; capture exact URL, retrieval timestamp, archive hash, byte size and source license.
2. Stage original artifacts under bounded storage; verify manifest and archive safety; inspect CRS, geometry kinds, fields (case/type/width/encoding), counts, bounding boxes, vertex counts, missing/sentinel values, invalid geometry, ID collisions, name availability and source rank ranges. Retain raw receipts and deterministic schema fingerprint.
3. Produce machine-readable selection and field maps, recording drop/normalize/repair policies. Crosswalk feature registry with previous snapshot; explicit deleted/new/renamed/split/merged IDs and per-scale variants. Do not bind worldviews using labels alone.
4. Compile canonical pack: header/schema, source lock, logical identity and alias index, layer blocks, geometry, optional label/name index, coverage, dependency manifest and content SHA-256. Stable sorting, canonical encoding and reproducible output independent of host enumeration/order. Runtime has no GIS tool dependency.
5. Qualification: two clean compiles compare hashes; validate topology/edge convention, label coverage, projection fixtures, geometry and attribute loss, per-layer/memory/time budget, representative maps in multiple locales/viewpoints and 50m-vs-10m comparison. Pin output snapshots and record reviewed change receipt.
6. Publish both approved immutable packs and manifests/checksums as distinctly named GitHub release assets, and include the approved compact pack bytes in their separate resource targets in the corresponding tagged package source. Library version is independent of data snapshot ID. No overwrite of old pack IDs; rollback through pinned package/release versions. An upstream announcement triggers review, not automatic installation. Consumers update their dependency and release a new app build. Release/CI verifies exact resource manifests and tests that each consumer links only the chosen profile. No runtime acquisition/export of a mutable catalog.

Initial source lock must identify at minimum provider release tag, exact layer variant, per-layer version, URL, source SHA-256, license and timestamp. Generated pack lock adds importer build, codec version, content hash, byte size, counts, bounds, profile and coverage. No invented checksums or fabricated import results in SC-R0.

## 6. Evidence and limits

Official sources, reviewed 2026-12-16:
- [Downloads and scales](https://www.naturalearthdata.com/downloads/)
- [110m cultural](https://www.naturalearthdata.com/downloads/110m-cultural-vectors/), [110m physical](https://www.naturalearthdata.com/downloads/110m-physical-vectors/)
- [50m cultural](https://www.naturalearthdata.com/downloads/50m-cultural-vectors/), [50m physical](https://www.naturalearthdata.com/downloads/50m-physical-vectors/), [50m raster](https://www.naturalearthdata.com/downloads/50m-raster-data/)
- [10m cultural](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/), [10m physical](https://www.naturalearthdata.com/downloads/10m-physical-vectors/), [10m raster](https://www.naturalearthdata.com/downloads/10m-raster-data/)
- [Release history and localized names](https://github.com/nvkelso/natural-earth-vector/releases), [v2.0 field semantics history](https://www.naturalearthdata.com/blog/miscellaneous/natural-earth-v2-0-0-release-notes/)

Representative schema cross-checks (secondary, not pinned source authority):
- [Admin0 sample schema](https://api.mapserverstudio.net/mapserver/naturalearth/ogcapi/collections/ne_10m_admin_0_countries/items?f=html&limit=10&offset=30)
- [Populated places schema example](https://eomaps.readthedocs.io/en/dev/user_guide/map_features/naturalearth_features.html)
- [Airport/elevation schema example](https://m4cc-ms.esri.com/arcgis/rest/services/NaturalEarth_m4cc/MapServer/layers)

Open admission items: exact raw artifact catalog and hashes; schema completeness and source encodings; per-scale crosswalk counts; geometry/edge profile; selected country/lake/boundary pairing; actual size, accuracy, render and label quality; pack codec and SwiftPM resource isolation. This is a source-backed architecture and intake plan, not a claim of executed ingestion.
