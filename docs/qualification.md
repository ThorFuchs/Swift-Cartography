# SC-R0 — Implementation waves and qualification plan

Date: 2026-12-16. Status: proposed engineering plan. No executable package, source artifacts, builds, tests or performance measurements are claimed yet.

## 1. Release discipline

The architecture, source catalog, source admission, implementation, and release are different states. A wave closes only when its named deliverables and evidence are present. A missing input, unsupported geometry, unmeasured threshold or unresolved authority is HOLD, not PASS. A fixture records source inputs, pinned tool/runtime versions, commands, output hashes, observations and a clear expected result. Distinguish exact structural comparisons from measured numeric/render tolerances; never silently accept approximate output.

## 2. Waves

| Wave | Deliverable | Gate |
| --- | --- | --- |
| SC01 — Domain | SwiftPM scaffold, typed coordinates, GeoPoint/GeoPath/GeoRing/GeoPolygon/Place, finite geometry profile, diagnostics; lightweight GeoJSON adapter | Compile and test on supported hosts; reject invalid coordinates/edge models; explicit empty/earth, seam, pole, hole and complement cases. No general Place equality promise. |
| SC02 — Projection | Native stream pipeline, rotation, seam and horizon clipping, resampling, fitting, first equirectangular/Equal Earth/orthographic profiles | Independent analytic fixtures, pinned D3 differential for equivalent spherical conventions, clipping topology and bounded work; no seam-spanning artifacts. |
| SC03 — Source admission | Pinned Natural Earth release and selected original layer artifacts; complete exact inventory and field maps; cross-scale identity audit | Source SHA-256, license, per-layer revisions, encoding/CRS/geometry/schema/counts, ID/name/rank coverage, missing values, explicit dispositions. No source silently repaired or dropped. |
| SC04 — Offline catalog | Provider-neutral feature store, deterministic codec, Essentials and Standard candidate packs, name and ID indices | Two clean canonical builds; inspectable receipts, import-to-pack fidelity, stable IDs, valid names and aliases; size/load/peak-memory measurements. |
| SC05 — Map composition | MapSpec, shared planar scene, SVG adapter, base layers, legend, style and deterministic labels | Four vertical slices (world reference, regional thematic, globe inset, point/path); multilingual and collision/coverage evidence; reproducible output and diagnostic receipts. |
| SC06 — Extended profiles | Additional admitted projections and physical/cultural layer groups; optional 10m Detail candidate; transport point pilot | Compare 50m/10m at same frame/projection; quantitative and visual value; no mixed-scale cracks or false precision; size/performance envelope and explicit fallback. |
| SC07 — Acquisition | Immutable pack manifest, local install first, query/filter APIs; optional network transport only if justified | Tamper/truncation/cancellation/incompatibility/disk-pressure tests; atomic rollback, no network on render; consumer owns all dialogs/preferences. |
| SC08 — Release admission | Public API audit, examples, compatibility, license and data receipts; platform support and version policy | All declared support builds/tests; reproducible exports and offline installation; documented limitations, dependency audit and release candidate gate. |

Waves can overlap source inventory and projection implementation once their contracts are isolated. Do not start broad dataset import, projection expansion or networking before the vertical slices establish the real rendering contract. SC06 may reject a proposed Detail or specialist product without blocking the useful offline core.

## 3. Geometry and projection fixtures

| Family | Required examples and assertions |
| --- | --- |
| Coordinates | Invalid latitude, nonfinite value, longitude normalization, +180/-180, poles, longitude/latitude axis order, degrees/radians, deterministic codec; explicit optional altitude handling. |
| Geometry | Empty/Earth, absent geometry, point/path/area distinction, open path, ring closure, duplicate vertices, degeneracy, holes, multipolygons, enclave, disconnected islands, explicit large-region interior. Reject ambiguous/unsupported cases; no false equality. |
| Edges | Coordinate-linear vs great-circle on same vertices, antipodal ambiguity, source winding vs RFC 7946/D3, antimeridian split/stitched paths, ring/hole orientation, no invented geometry. |
| Projection | Known center/axis/limit/scale values, inverse where defined, rotation, singularities, polar/antimeridian bounds, orthographic hidden hemisphere and horizon, fitting and padding, non-square frame. |
| Clipping | Pacific-centered geometry, Fiji/Russia/Alaska seam, Antarctica, donut across a clip, multiple visible components, boundary on clip, invisible polygon/point; preserve fill and hole topology. |
| Numerics | Adaptive tolerance in output units, finite output, deterministic subdivision, maximum work/vertices, known-point tolerances, no NaN or unbounded recursion. Compare only equivalent computation models and edge policies. |
| Render | Explicit fill/stroke rules, shared boundaries, layer order, symbols independent of physical extents, user overlays, missing observations vs zero, no invalid SVG or off-frame overflow. |

Independent fixtures must cover analytic spherical cases and numerical limitations rather than relying exclusively on D3. Projection reference version, license and conventions pinned; explain genuine model differences instead of tolerating unexplained mismatches. Choose numerical tolerances per operation before accepting a candidate; benchmark proposed tolerance rather than claiming accuracy from a single image.

## 4. Data, identity and localization fixtures

Use pinned provider records after SC03. Sample mainland/archipelagic entities, tiny states, overseas map units, subdivisions, capitals, non-capital cities, airport codes, major river/lake, physical region and elevation point. Include missing ISO values, overlapping names, variant/alternate scripts, duplicate IDs, disputed-area classifications, ambiguous admin relations, and source records absent at a particular scale.

Test typed lookup by namespaced identifier and aliases, explicit missing/ambiguous results, no assumption all Natural Earth rows map to ISO countries, cross-scale matches only through the audited crosswalk, change receipts (rename/split/merge/deletion), label anchor vs true geometry, preservation of unknown classes. Test original/English/German, script-specific Chinese (Hans/Hant), Arabic or Hebrew with appropriate text shaping, unsupported locale fallback, missing localized name, and user-provided override. Test label ranks and collision constraints with deterministic tie-breaks and reasons for suppression. Locale changes must not change political geometry.

Qualification of worldview: default provider profile explicitly disclosed; disputed classifications preserved; alternate profile admitted only if matching layers, boundary treatment and label classes are consistent. A selected language is not a geopolitical POV selection. Test missing profile as explicit error/fallback according to request.

## 5. Vertical slices and LOD evidence

| Specimen | Initial profile | Main proof |
| --- | --- | --- |
| V01 World reference | Natural Earth 50m, Equal Earth or Natural Earth 1 after admission | Country/land, coast/boundary, capitals, names, graticule; default view and locale explicit. |
| V02 Regional thematic | Albers or another qualified regional profile; e.g. Europe | Country/adm1 as admitted, author data keyed by IDs, missing-data style, legend, water coherence. |
| V03 Locator globe | Orthographic, Essentials | Horizon/seam clipping, small output, selected region highlight and inset. |
| V04 Point and path | Qualified regional/world projection | User coordinates, capital/airport marker, explicit path/geodesic, style in display units, no navigation claim. |
| V05 Physical atlas | Standard, regional view | Rivers, lakes, marine/physical labels and selected elevation points; suppression and label coverage. |
| V06 Detail comparison | Same region/viewport/projection/theme at 110m/50m/10m | Quantify retained relevant islands/coast/boundaries, projected deviations, geometry count, output bytes, memory and elapsed time; inspect seam/label quality. |

At least small locator (e.g. 240x160), document map (800x500), and large export (2400x1500 or equivalent declared output units) to establish whether more source detail survives visual tolerance. These sizes are test profiles, not API defaults. Compare fixed conditions, sample multiple regions with complex coastline and holes, do not claim geographic accuracy based on higher vertex count. LOD policy may use projected deviation and feature relevance subject to resource limits. A detail pack is admitted only if it yields materially visible benefit for a supported archetype without disproportionate cost; otherwise defer it. No arbitrary zoom or automatic network fetch.

## 6. Measurement and acceptance envelopes

Proposed, not measured: Essentials <=3 MiB compressed; Standard <=10 MiB compressed and <=25 MiB installed; optional Detail <=30 MiB compressed per first pack unless justified otherwise. Record code-only app baseline vs data-enabled app separately. Report artifact sizes, vertex/features, peak RSS/decoded memory, cold/warm query/load, projection, text placement, SVG generation, and end-to-end render timings with platform, architecture, toolchain and fixture. Do not establish device-independent latency promises before baseline. Compare at least native macOS and Linux; evaluate iOS package integration and WASI independently when relevant. Bound pathological inputs before performance optimization.

## 7. Repository deliverables

Suggested paths:

- docs/architecture.md — domain, ownership, pipeline, projection and packaging decisions.
- docs/natural-earth.md — reviewed source catalog, metadata, data policy and update design.
- docs/qualification.md — this plan.
- Data/SourceLocks/ — machine-readable exact source selection and artifact locks (after SC03).
- Data/FieldMaps/ — per-layer typed mappings, exclusions, null/repair rules.
- Data/PackManifests/ — immutable compiled pack receipts (after SC04).
- Tests/Fixtures/ — analytical, source, numerical, identity, locale and render fixtures with manifests.
- Reports/ — per-wave evidence, reference diffs, size/performance results and admission decisions.

Do not commit bulk raw archives or generated packs to Git by default. Keep exact source receipts, small fixtures and manifests in repository; immutable large assets via reviewed release artifacts or consumer-provided storage. Decide actual distribution/licensing details before releasing code or data. No production API, tests, locks, data assets or CI claimed by this plan.

## 8. Immediate next deliverable

SC01 finite model and SC03 read-only source inventory are complementary: establish the type/edge/identity contracts, then inspect pinned originals to test assumptions before choosing the executable codec and data profile. The initial renderer requires only a small, deliberately qualified geometry fixture. The catalog need not wait for full projection support. The first end-to-end release gate is an offline 50m world and regional map with correct geographic semantics and reproducible export, not the number of dataset files imported.
