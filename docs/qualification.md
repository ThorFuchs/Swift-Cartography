# SC-R3 — Implementation waves and qualification plan

Progress 2026-12-20: SC01 implemented ([report](../Reports/SC01-domain.md)); SC02 implemented for Equirectangular, Equal Earth and Orthographic (SC06 adds Natural Earth I, Albers, azimuthal equal-area) ([report](../Reports/SC02-projection.md)); SC03 inventory, source lock and field-map admission done ([inventory](../Reports/SC03-natural-earth-inventory.md), [admission](../Reports/SC03-admission.md)); SC04 offline catalog implemented ([report](../Reports/SC04-offline-catalog.md), [format](pack-format.md)); SC05 map composition implemented ([report](../Reports/SC05-map-composition.md)) with labels ([SC05b](../Reports/SC05b-labels.md)); SC06 part 1: detail comparison, level of detail, S12, airports ([report](../Reports/SC06-detail-comparison.md)); SC06 part 2: Natural Earth I, Albers, azimuthal equal-area, equal-area goal, locator inset ([report](../Reports/SC06-projections-insets.md)); SC07 distribution: resource products, consumer isolation, release assets ([report](../Reports/SC07-distribution.md)); SC08 release admission: API listings, support and version policy, dependency and notice receipts, release gate ([report](../Reports/SC08-release-admission.md), [policy](support.md)). SC01b closes the SC01 topology HOLD: self-intersection, ring crossing, hole and polygon nesting for both edge models, pack findings recorded ([report](../Reports/SC01b-topology.md)). SC09 closes the SC05 HOLD items for typed filters, the legend and hemisphere maps ([report](../Reports/SC09-filters-legend-hemispheres.md)). Releases: 0.1.0, 0.2.0, 0.3.0, 0.4.0.

Date: 2026-12-16. Status: engineering plan revised to implement the user-selected two-product distribution model and the pure-cartography [SC-R2 specimen policy](specimens.md) plus [SC-R3 declarative input contract](declarations.md). No executable package, source artifacts, builds, tests or performance measurements are claimed yet.

## 1. Release discipline

The architecture, source catalog, source admission, implementation, and release are different states. A wave closes only when its named deliverables and evidence are present. A missing input, unsupported geometry, unmeasured threshold or unresolved authority is HOLD, not PASS. A fixture records source inputs, pinned tool/runtime versions, commands, output hashes, observations and a clear expected result. Distinguish exact structural comparisons from measured numeric/render tolerances; never silently accept approximate output.

## 2. Waves

| Wave | Deliverable | Gate |
| --- | --- | --- |
| SC01 — Domain | SwiftPM scaffold, typed coordinates, GeoPoint/GeoPath/GeoRing/GeoPolygon/Place, finite geometry profile, diagnostics; lightweight GeoJSON adapter | Compile and test on supported hosts; reject invalid coordinates/edge models; explicit empty/earth, seam, pole, hole and complement cases. No general Place equality promise. |
| SC02 — Projection | Native stream pipeline, rotation, seam and horizon clipping, resampling, fitting, first equirectangular/Equal Earth/orthographic profiles | Independent analytic fixtures, pinned D3 differential for equivalent spherical conventions, clipping topology and bounded work; no seam-spanning artifacts. |
| SC03 — Source admission | Pinned Natural Earth release and selected original layer artifacts; complete exact inventory and field maps; cross-scale identity audit | Source SHA-256, license, per-layer revisions, encoding/CRS/geometry/schema/counts, ID/name/rank coverage, missing values, explicit dispositions. No source silently repaired or dropped. |
| SC04 — Offline catalog | Provider-neutral feature store, deterministic codec, Standard 50m and Detail 10m candidate packs with shared schema, name and ID indices | Two clean canonical builds; inspectable receipts, import-to-pack fidelity, stable IDs, valid names and aliases; size/load/peak-memory measurements. |
| SC05 — Map composition | Typed MapRequest/MapSpec, normalized layer bindings, preset expansion, shared planar scene, SVG adapter, base layers, legend, style, specimen presets and deterministic labels | Four vertical slices (world reference, regional reference/window, country silhouette/locator, point/path); declaration expansion/validation and native/wire semantic parity, multilingual and collision/coverage evidence; reproducible output and diagnostic receipts. |
| SC06 — Extended profiles | Additional admitted projections and qualified specimens (physical reference, globe/inset, gazetteers, polar/seam/grid); both 50m and 10m baseline layer rosters, including airport and port points | Compare 50m/10m at same frame/projection; quantitative and visual value; no mixed-scale cracks or false precision; size/performance envelope and explicit missing-data diagnostics. |
| SC07 — Distribution | Two distinct SwiftPM resource-bearing targets/products, pinned packs and manifests, GitHub release assets and consumer integration | Independent Standard-only, Detail-only, and code-only consumer builds; inspect resource bundle contents and prove no other profile embedded; manifest/schema/integrity checks, reproducible assets, no runtime or build-plugin fetch. |
| SC08 — Release admission | Public API audit, examples, compatibility, license and data receipts; platform support and version policy | All declared support builds/tests; reproducible exports and offline installation; documented limitations, dependency audit and release candidate gate. |
| SC09 — Filters, legend, hemispheres | Typed layer filters (§5.1 subset), legend decoration, twin-hemisphere extent, presets S03, S04, S08, S19; then boundary companion layers and region filters | Three-valued evaluation with receipts for rejected and undecided features; exact bounds test for both edge models; legend never covered by labels; golden SVGs; new pack ids for any data change. |

Waves can overlap source inventory and projection implementation once their contracts are isolated. Do not start broad dataset import or projection expansion before the vertical slices establish the real rendering contract. Both data products are planned; if Detail qualification fails, hold its release independently rather than replacing it with a runtime installer. No acquisition workstream in v1.

## 3. Geometry and projection fixtures

| Family | Required examples and assertions |
| --- | --- |
| Coordinates | Invalid latitude, nonfinite value, longitude normalization, +180/-180, poles, longitude/latitude axis order, degrees/radians, deterministic codec; explicit optional altitude handling. |
| Geometry | Empty/Earth, absent geometry, point/path/area distinction, open path, ring closure, duplicate vertices, degeneracy, holes, multipolygons, enclave, disconnected islands, explicit large-region interior. Reject ambiguous/unsupported cases; no false equality. |
| Edges | Coordinate-linear vs great-circle on same vertices, antipodal ambiguity, source winding vs RFC 7946/D3, antimeridian split/stitched paths, ring/hole orientation, no invented geometry. |
| Projection | Known center/axis/limit/scale values, inverse where defined, rotation, singularities, polar/antimeridian bounds, orthographic hidden hemisphere and horizon, fitting and padding, non-square frame. |
| Clipping | Pacific-centered geometry, Fiji/Russia/Alaska seam, Antarctica, donut across a clip, multiple visible components, boundary on clip, invisible polygon/point; preserve fill and hole topology. |
| Numerics | Adaptive tolerance in output units, finite output, deterministic subdivision, maximum work/vertices, known-point tolerances, no NaN or unbounded recursion. Compare only equivalent computation models and edge policies. |
| Render | Explicit fill/stroke rules, shared boundaries, layer order, symbols independent of physical extents, explicit resolved user overlays, missing geographic feature diagnostics, no invalid SVG or off-frame overflow. |

SC-R3 adds declaration-contract fixtures: exact preset expansion/version, explicit vs preset requests yielding equivalent plans, ordered list replacement (including empty lists), unknown fields/enums and duplicate keys, geometry/role and source-capability validation, missing references, locale/label controls, subject vs extent vs filter independence, view/domain mismatch, inset frame/transform independence, and code-only author geometry. See [declaration qualification](declarations.md#9-qualification-and-next-implementation-decisions). The example corpus is JSON documentation, not executable proof.

Independent fixtures must cover analytic spherical cases and numerical limitations rather than relying exclusively on D3. Projection reference version, license and conventions pinned; explain genuine model differences instead of tolerating unexplained mismatches. Choose numerical tolerances per operation before accepting a candidate; benchmark proposed tolerance rather than claiming accuracy from a single image.

## 4. Data, identity and localization fixtures

Use pinned provider records after SC03. Sample mainland/archipelagic entities, tiny states, overseas map units, subdivisions, capitals, non-capital cities, airport codes, major river/lake, physical region and elevation point. Include missing ISO values, overlapping names, variant/alternate scripts, duplicate IDs, disputed-area classifications, ambiguous admin relations, and source records absent at a particular scale.

Test typed lookup by namespaced identifier and aliases, explicit missing/ambiguous results, no assumption all Natural Earth rows map to ISO countries, cross-scale matches only through the audited crosswalk, change receipts (rename/split/merge/deletion), label anchor vs true geometry, preservation of unknown classes. Test original/English/German, script-specific Chinese (Hans/Hant), Arabic or Hebrew with appropriate text shaping, unsupported locale fallback, missing localized name, and user-provided override. Test label ranks and collision constraints with deterministic tie-breaks and reasons for suppression. Locale changes must not change political geometry.

Qualification of worldview: default provider profile explicitly disclosed; disputed classifications preserved; alternate profile admitted only if matching layers, boundary treatment and label classes are consistent. A selected language is not a geopolitical POV selection. Test missing profile as explicit error/fallback according to request.

## 5. Vertical slices and LOD evidence

| Specimen | Initial profile | Main proof |
| --- | --- | --- |
| V01 World reference | Natural Earth 50m, Equal Earth or Natural Earth 1 after admission | Country/land, coast/boundary, capitals, names, graticule; default view and locale explicit. |
| V02 Regional reference/window | Albers or another qualified regional profile; e.g. Europe | Country and city selection, layer toggles, geographic symbol key, localized labels, water coherence; adm1 only if admitted. |
| V03 Country silhouette/locator | Qualified country/regional projection; optional orthographic inset in SC06 | Focus vs context, disconnected components, fit, highlight; orthographic horizon/seam when admitted. |
| V04 Point and path | Qualified regional/world projection | User coordinates, capital/airport marker, explicit path/geodesic, style in display units, no navigation claim. |
| V05 Physical atlas | Standard, regional view | Rivers, lakes and elevation points, labels as supplied; extended marine/physical label layers only if separately admitted. |
| V06 Detail comparison | Same region/viewport/projection/theme at 50m/10m (110m reference optional) | Quantify retained relevant islands/coast/boundaries, projected deviations, geometry count, output bytes, memory and elapsed time; inspect seam/label quality. |

Extended fixtures, palette/adjacency checks, airport and port gazetteers, geographic grid/projection illustration and consumer overlay witness are specified in [SC-R2 specimens](specimens.md#6-capability-and-execution-plan). Required geographic layers must be available; optional absent companions produce diagnostics, not invented content. Analytical data classification and missing observation values are tested by diagram engines, not Cartography. Validate a resolved style/geometry consumer bridge with the same projection and clipping.

At least small locator (e.g. 240x160), document map (800x500), and large export (2400x1500 or equivalent declared output units) to establish whether more source detail survives visual tolerance. These sizes are test profiles, not API defaults. Compare fixed conditions, sample multiple regions with complex coastline and holes, do not claim geographic accuracy based on higher vertex count. LOD policy may use projected deviation and feature relevance subject to resource limits. The Detail product must demonstrate materially visible benefit for supported archetypes without disproportionate cost; otherwise hold its publication pending evidence. No arbitrary zoom, cross-profile runtime substitution or automatic network fetch.

## 6. Measurement and acceptance envelopes

Proposed, not measured: Standard <=10 MiB compressed and <=25 MiB installed; Detail <=30 MiB compressed for the fixed nine-layer baseline unless justified otherwise; installed Detail budget to be measured. Record code-only app baseline vs data-enabled app separately. Report artifact sizes, vertex/features, peak RSS/decoded memory, cold/warm query/load, projection, text placement, SVG generation, and end-to-end render timings with platform, architecture, toolchain and fixture. Do not establish device-independent latency promises before baseline. Compare at least native macOS and Linux; evaluate iOS package integration and WASI independently when relevant. Bound pathological inputs before performance optimization.

### 6.1 Product separation witnesses

- Fresh consumer A depends only on CartographyStandard: build, run offline after dependency checkout, validate the 50m pack receipt, render all required baseline layer types, inspect installed resources and assert no 10m bundle/bytes.
- Fresh consumer B repeats the same source-level workflow with CartographyDetail, verifying only 10m resources and compatible provider/MapSpec surfaces. Compare manifests and measured application footprint to A.
- Fresh consumer C uses the data-free engine and author geometry; no Natural Earth resource bundles in output. If a consumer intentionally links both, document explicit selection and ensure bundles do not collide; this is not the standard build.
- Verify package resource lookup through the owning module, both resource manifests and selected snapshots, incompatible schema, absent/corrupt resource diagnostics, no hidden cross-target dependency, no runtime networking and no build plugin downloading data. Test package resource behavior in CLI and an actual supported app integration. Check source checkout size separately from app bundle size.
- Rebuild the 50m and 10m packs from pinned sources, compare canonical asset hashes to tagged resources and GitHub release assets, include license and attribution. Test selecting each pinned version offline after checkout. No release of unqualified profile or silent fallback.

## 7. Repository deliverables

Suggested paths:

- docs/architecture.md — domain, ownership, pipeline, projection and packaging decisions.
- docs/natural-earth.md — reviewed source catalog, metadata, data policy and update design.
- docs/specimens.md — versioned cartographic recipes, projection suitability, layer capability gates and ownership boundary.
- docs/declarations.md — property-level candidate MapRequest/MapSpec, input datasets, validation and resolver contract.
- Examples/MapDeclarations/SC-R3.json — fifteen illustrative input declarations; promote to executable fixtures only after schema and capability admission.
- docs/qualification.md — this plan.
- Data/SourceLocks/ — machine-readable exact source selection and artifact locks (after SC03).
- Data/FieldMaps/ — per-layer typed mappings, exclusions, null/repair rules.
- Data/PackManifests/ — immutable compiled pack receipts (after SC04).
- Tests/Fixtures/ — analytical, source, numerical, identity, locale and render fixtures with manifests.
- Reports/ — per-wave evidence, reference diffs, size/performance results and admission decisions.

Do not commit bulk raw source archives to Git. Keep exact source receipts, small fixtures and manifests in repository. Include only approved compact compiled packs in their separate SwiftPM resource targets at tagged package revisions so ordinary builds do not need a data download beyond checkout. Publish identical packs and manifests as immutable GitHub release assets. Decide actual distribution/licensing details before releasing code or data. No production API, tests, locks, data assets or CI claimed by this plan.

## 8. Immediate next deliverable

SC01 finite model and SC03 read-only source inventory are complementary: establish the type/edge/identity contracts, then inspect pinned originals to test assumptions before choosing the executable codec and data profile. The initial renderer requires only a small, deliberately qualified geometry fixture. The catalog need not wait for full projection support. The first end-to-end release gate is an offline 50m world and regional map with correct geographic semantics and reproducible export; qualify the 10m product against the same API and layer roster before releasing it.
