# SC-R2 — Cartographic specimens, composition and projection policy

Date: 2026-12-16. Status: conceptual design baseline, not a rendered atlas or implementation qualification. This wave narrows the product boundary to pure cartography, retaining SC-R1's two offline products and nine baseline layers. The examples below are proposed reproducible specimens, not screenshots or evidence that data/projections have been admitted.

## 1. Product boundary

> Since 2026-12-23 Swift-Cartography also draws thirteen types of data maps itself ([data maps](data-maps.md)). The division below describes the original boundary.

A cartographic map is a deliberately generalized representation of geography: what exists where, its shape, names, spatial relationships, and the geographic classes of its features. A map need not display everything. A country silhouette, a city gazetteer, a physical reference map, a port map and a geographic grid are first-class maps of the same kind at the architecture boundary. No raster, satellite imagery, street/navigation data, digital elevation model, terrain shading or online tile service in this product.

Distinguish three levels:

| Level | Owns | Does not own |
| --- | --- | --- |
| Geographic domain/catalog | Places, points, paths, feature IDs, classification, geographic attributes, names, provenance and coverage | Screen positions, palette, arbitrary observations |
| Swift-Cartography | Geographic selection, projection/clipping/fitting, geographic symbolization, map composition, labels, reference legends, annotations, resolved paths and anchors | Statistical joins, numeric/categorical value encoding, scale/bin computation, charts or data-driven analytical legends |
| Consumer / diagram engine | External observations, ID joins with coverage, measures and encodings, choropleths, proportional symbols, dot density, graduated color, data flows, heatmaps, cartograms, analytical legends | Independent competing geographic projection or silent boundary reinterpretation |

Selection/focus highlighting is cartography: e.g. mark Italy in Europe. An atlas may label known elevation in metres and choose which source-ranked cities are included; capital/airport categories are intrinsic geographic classifications. It may color countries for legibility (not measured value). A map coloring countries by GDP, categories from a user table or circles sized by population is the diagram engine even when the underlying catalog contains a population estimate. A supplied geographic path may be displayed; no inferred travel route, flow magnitude or network analytics. A city point is not a footprint, a peak point is not terrain, a port point is not a shipping route.

Interop contract: consumers resolve catalog IDs and obtain a stable, read-only projection/frame context plus projected geometries/anchors (with source IDs, visible/clipped/missing state). They can compose already-resolved planar overlays or supply explicit geographic geometry and resolved visual style to the same projection/scene engine. The diagram engine owns join/missing-value diagnostics, visual encodings and its own analytical legend. All layers share a transformation, clip, ordering and collision/exclusion contract; no independent approximated projection. No generic observation/scale/choropleth type in CartographyCore. A consumer compatibility witness may paint externally styled features without making that a cartographic specimen or adding chart dependencies.

## 2. A factorized model, not subclasses for map types

The candidate property-level contract and native/wire authoring surface are defined in [SC-R3 declarations](declarations.md); the catalogue below continues to own specimen intent and projection suitability. [Fifteen illustrative requests](../Examples/MapDeclarations/SC-R3.json) demonstrate representative combinations.

A specimen is an inspectable, versioned recipe (a collection of defaults, applicability, required/optional layers and suggested projection). An editable MapSpec represents one requested map; arbitrary compositions are not constrained to the presets. Presets expand into MapSpec, not alternate renderers.

| Axis | Proposed values/contracts |
| --- | --- |
| Subject | Earth, hemisphere, selected catalog feature(s) by qualified ID, author geography, geographic bounds, explicit region membership. Multiple subjects allowed; distinguish selected focus from map contents. |
| Inclusion and extent | Fit subject, explicit antimeridian-aware bounds, center/angular view, fit specified layer set; padding and aspect ratio. Isolate geometry, highlight in context, or frame region with context. Selection/filter and frame clipping are different. Do not equate bounds with geographic region membership. |
| Projection | Family, center/rotation, standard parallels or other required parameters, computation model, geographic domain and tolerance. Default depends on extent, intent, shape and output; explicit override supported. |
| Feature layers | List of typed layer requests, inclusion predicates (feature class, IDs, source rank, region relation), required/optional status, geometry and worldview variant, role, draw order. Data product is selected at build time, not by MapSpec. |
| Theme | Fill/stroke/opacity, intrinsic class symbol rules, color-class palette, typeface/size, halo, label color, focus/context policy. No data value-to-style scales. |
| Labels | Locale and explicit fallback, name variant, geographic feature classes, importance, density, placement constraints, reserved annotation regions, abbreviation/units, metrics provider. |
| Decorations | Optional graticule, coordinate ticks, frame/neatline, title, source/worldview credit, cartographic symbol key, local scale indicator, orientation, author annotations. |
| Layout | Finite output dimensions and units, margins, clipping shape, optional independent inset map specs and connectors, export/font profile. |

Suggested conceptual surface (not frozen Swift API):

```text
MapSpec
  = SubjectSelection + ExtentPolicy + ProjectionRequest
  + [LayerSpec] + MapTheme + LabelPolicy
  + MapFrame + [MapDecoration] + [InsetSpec]
  + CatalogSnapshotRef + Worldview + LocalePolicy

SpecimenPreset(id, version, defaults, requiredCapabilities, guidance)
  -> expand(overrides)
  -> validate + resolve(snapshot, outputProfile)
  -> ResolvedMap(plan, diagnostics, transform, scene)
```

Resolution order: resolve IDs and source variants -> verify required/optional capabilities -> select spatial/semantic content -> resolve focus and extent -> choose/validate projection and frame -> generalize/query/project/clip all layers -> symbolize and place labels -> decorate and compose insets -> immutable scene. Record resolved parameters, IDs, class/color choices, source version and diagnostics. Re-resolution is deterministic for pinned inputs and fonts. Optional absent layers report absence; required absent layers hold the requested specimen. No hidden fetch, default substitution of another source scale, implicit worldview change or projection switch. If an explicit projection is unsuitable but computationally valid, warn (and allow an informed override). Invalid domain, singularities within required visible area, unsupported projections or nonfinite parameters must be rejected or handled by explicitly declared clipping. Report suppressed or clipped features. Nonexistent subject is not an empty valid map.

## 3. Specimen atlas

B = feasible using the nine-layer baseline in principle (source fields, topology and projection still need qualification); C = depends on separately admitted companion data or capability; X = outside product. Generated graticules/decorations are not extra provider layers. Views below are recipes; all B rows may be composed in either Standard (50m) or Detail (10m) subject to actual coverage. A thin political border derived from qualified country geometry may be used for a simple reference map; classified border portrayal requires a coherent companion line layer. Small-state symbols need qualified anchors (or explicitly supplied author anchors); absence must be signaled.

| ID / specimen | Subject and framing | Main layers and semantic selection | Projection default / alternatives | Gate |
| --- | --- | --- | --- | --- |
| S01 World outline | Earth | Land, coastline; optional grid | Natural Earth 1 / Equal Earth, equirectangular | B |
| S02 Political world atlas | Earth | Admin0, water/coast, names, capital option; country palette | Natural Earth 1 / Equal Earth | B; classified borders & tiny-state anchors C |
| S03 World capitals | Earth | Populated places filtered by explicit capital classification, neutral land & borders | Natural Earth 1 / Equal Earth | B |
| S04 World cities | Earth | Rank-filtered populated places, names; not all municipalities | Natural Earth 1 / Equal Earth | B |
| S05 Continental reference | E.g. Africa | Country borders, countries, cities and optional physical layers | Equal Earth crop or configured regional conic; azimuthal alternatives | B |
| S06 Regional reference | E.g. Europe | Country polygons, capitals/cities, hydrography | Lambert conformal conic / Albers; center and parallels tuned | B |
| S07 Country outline | E.g. Italy | Isolated selected Place, all admitted disconnected components, fill/outline | Regional projection suited to extent / azimuthal or conic | B |
| S08 Country gazetteer | E.g. Germany | Country focus, cities within audited admin relation or explicit spatial selection, optional hydrography | Lambert conformal conic / Albers or a local projection | B |
| S09 Country locator | E.g. Portugal in Europe | Selected country highlighted; neighboring geography neutral; focus marker optional | Regional conformal or equal-area / orthographic inset | B |
| S10 Island or archipelago | E.g. Indonesia selected extent | Country/land, coastlines, cities, optional ports; handle seam & islands | Regional azimuthal or suitable equatorial cylindrical; world compromise crop | B; minor islands C |
| S11 Arbitrary map window | Author bounds, e.g. western Mediterranean | Any selected base layers, explicit optional/required flags | Extent-appropriate choice / explicit override | B |
| S12 Physical reference | E.g. central Europe | Land, coast, lakes, rivers, selected elevations; neutral/no political fill | Regional conic / azimuthal; global compromise for world | B (not relief) |
| S13 Hydrographic reference | E.g. major South American rivers | Rivers/lake centerlines + lakes, optional labels, muted land | Regional equal-area or conformal | B (not drainage-basin/network inventory) |
| S14 Lakes and reservoirs | E.g. Great Lakes region | Lake/reservoir area and labels, context drainage, land/coast | Regional conic / azimuthal | B |
| S15 Peaks and elevation points | E.g. Alps or Himalayas | Point symbols, names, elevation text with verified units; no contour/terrain | Regional conformal / azimuthal | B (catalog coverage varies) |
| S16 Airports | World or regional window | Airport points, optional admitted IATA/GPS/ICAO names, land and context cities | World compromise / regional conformal | B (not operational airport chart) |
| S17 Ports | E.g. North Sea / Baltic | Port points, coastline, optional inland context | Regional conformal / azimuthal | B (not navigation chart) |
| S18 Coastal reference | E.g. eastern Mediterranean | Coast, land, ports, lakes optional; marine labeling optional | Regional conformal / azimuthal | B; marine names C |
| S19 Hemisphere / globe | E.g. Pacific-facing Earth | Land, coast, optional political boundaries and focus | Orthographic, centered on chosen coordinate | B |
| S20 Pacific-centered reference | Date-line crossing frame or world | Land, countries, boundary context, islands and cities | Recentred Natural Earth 1 / Equal Earth, orthographic | B |
| S21 Polar reference | Arctic or Antarctica | Land, coast, sparse names, graticule; separate ice extents only if admitted | Polar-centered azimuthal / future stereographic | B limited to qualified projection; ice C |
| S22 Distance-centered map | World cap around Munich or a user point | Author origin, geography, optional equidistance circles when metric is qualified | Azimuthal equidistant | B for projection; distance rings C until metric admission |
| S23 Geographic grid / projection illustration | Earth/hemisphere | Graticule, outline, equator/tropics/polar circles if explicitly generated | Any admitted projection with finite declared domain | B |
| S24 Small locator inset | Country + globe/region | Minimal land, focus highlight, simple boundary; separate pane | Orthographic / regional or world outline | B |
| S25 Subnational administrative atlas | Country/region | Admin1 units and classified boundaries, labels, cities | Lambert conformal conic / Albers / appropriate local projection | C: admitted admin1 coverage |
| S26 Named physical & marine atlas | World or region | Physical region/sea names, mountains, oceans, hydrography | World compromise / regional projection | C: physical/marine labels |
| S27 Ice and polar physical atlas | Polar regions | Coastline, ice shelves/glaciation, distinct semantics | Polar azimuthal / stereographic | C: ice and projection admission |
| S28 Relief / city street / nautical / thematic statistical map | Various | DEM, transit/routes, navigational depths, arbitrary data encodings | Outside pure vector reference product | X: separate product/workstream |

S07–S11 deliberately differ in what is selected, what remains visible and how fit is computed. S11 is the general form; the other recipes make common editorial purposes easy. S24 is a composition of independent resolved views, not a distinct geometry kernel. S28 is an exclusion row, not an implementation target. A named place such as a country selected via ID uses the catalog's actual semantics, not an implicit ISO-to-sovereignty mapping. Overlapping geographic labels do not imply polygon membership. No guarantee that all named islands or mountain ranges have their own geometry in the baseline.

## 4. Projection suitability: sparse recommendations, composable specification

Projection is orthogonal to content (the very same country or rivers can be reprojected), but the useful defaults form a sparse matrix because extent/shape, distortion and purpose matter. No planar projection simultaneously preserves all area, distances, direction and shape over a global surface. Choose a default family by view, then by distortion goal. Center, orientation, standard parallels, limits and fitting are meaningful independent parameters.

Legend: P = preferred candidate, A = reasonable alternative with suitable parameterization, L = limited/special purpose, — = generally poor or cannot show requested extent as one ordinary view. This is a conceptual suitability matrix, not an API legality or solved distortion matrix; review exact extent (including very large or disconnected countries), domain and parameters.

| View | Natural Earth 1 / Robinson-type compromise | Equal Earth | Orthographic | Albers equal-area conic | Lambert conformal conic | Azimuthal equidistant | Mercator | Equirectangular | Polar stereo (later) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Full world atlas | P | P | — | — | — | L | L (cut poles) | A | — |
| Global size comparisons | L | P | — | — | — | L | — | L | — |
| Hemisphere / globe | L | A | P | L | L | A | — | L | A |
| Broad midlatitude E-W region | A | A | A | P | P | A | A (bounded lat) | L | L |
| Equatorial / broad tropical region | A | A | A | L | L | A | A (bounded lat) | A | — |
| Compact country/window | A | A | A | A | P | P/A | A (bounded lat) | L | L |
| Long N-S / oblique region | L | A | A | L | L | A | A (bounded lat) | L | L |
| Polar cap | — | L | A | L | L | P | — | L | P |
| Centered distances | — | — | — | — | — | P | — | — | — |
| Projection/graticule teaching | P | P | P | P | P | P | P (domain) | P | P (later) |

Notes:
- Natural Earth 1 is the proposed compromise implementation; Robinson is a comparison/reference family, not a new implementation commitment. Equal Earth preserves area in its qualified computation model and is useful even for pure reference maps where size perception matters. Orthographic depicts one visible hemisphere, not a whole-world map. 
- Albers serves equal-area regional views and Lambert conformal conic local angular fidelity, particularly midlatitude areas with substantial east-west spread. For a compact region, choose actual shape/latitude rather than assigning a conic to every country. Strongly north-south or oblique extents may benefit from transverse/oblique or local projections; transverse Mercator and Lambert azimuthal equal-area, stereographic and other variants are later candidates after proof, not required for all B specimens. 
- Azimuthal equidistant preserves spherical distances from the projection center in the initial spherical profile, not pairwise distances everywhere; antipodal behavior needs qualification. Do not display ellipsoidal metric precision from this alone. 
- Mercator is conformal on its finite domain, highly distorts areas toward poles and excludes poles; use only for explicit intent, not default atlas or global size comparison. Equirectangular is useful for coordinate/grid illustration and debugging, not an equal-area projection. A country fit cannot repair a poor projection.
- Expose reusable projection capabilities and validity rather than hardcoding one per map purpose. Suggested defaults: world compromise; world area-sensitive Equal Earth; hemisphere orthographic; compact/midlatitude regional choose conic or azimuthal with parameters; polar azimuthal; explicit centered-distance AEQD. Distortion evaluation and unsupported-domain fixtures may refine them. No automatic fit-based choice that silently changes a previously stored explicit projection.
- Parameters that determine shape/scale must be persisted. Local scale varies; show reference point/line and metric model, else omit bar; north indicators refer to a specified position and orientation or graticule rather than unconditional up. Insets get their own scale/projection and a clear boundary.

## 5. Political palette, symbols and atlas conventions

No reviewed source imposes a universal RGB assignment for countries. There are standards for portraying features, not a universal color identity for France or Germany. Natural Earth already carries useful MAPCOLOR families: source forum documentation describes seven, eight, nine and thirteen classes for avoiding same-colored neighbors; exact field spelling, type, presence, nulls and consistency at each chosen scale/worldview must be audited (candidate fields MAPCOLOR7/8/9/13). These are indices, not colors, statistical measures or political recognition. Color assignment and palette are distinct.

Proposed policy:
1. MapTheme supports neutral land/border, political adjacency, selected-feature focus and monochrome outline. Default political palette is restrained qualitative (categorically distinct muted hues, similar visual weight), not a rainbow ordered scale. Water/land, label, focus/accent and linework are independent roles. No prescribed geopolitical color semantics or one color per country requirement.
2. Prefer an admitted Natural Earth color-class field, initially test seven/eight/nine against the full visible coherent admin0 catalog, both builds, and relevant worldview. Select palette with enough entries and explicitly map class to paint. Persist field/class, palette version, feature identity, and assignment rules; use stable assignment across crops/insets whenever possible. Do not perform per-window recoloring by default.
3. Audit shared-edge adjacency (not point contact, not screen intersection, not invented proximity); tests with disconnected territories/enclaves and overlaps/disputes. Four-color theorem is not a mandatory four-color palette: a logical country with disconnected pieces constrained to the same color may change the graph problem; different worldview, geometry or adjacency choices matter. Qualified adjacency/graph coloring is a future alternative, not a blocker for neutral atlas. On missing/conflicting classes use explicit diagnostic/neutral treatment or a separately qualified deterministic coloring rule; never a silent random color. Borders distinguish countries even when hue is not distinguishable.
4. Palette guidance: categorical/qualitative schemes (ColorBrewer) for legibility; verify lightness, color-vision accessibility, contrast of labels/borders, printed grayscale, small view and export. Use no color alone for disputed status, focus or significant category. Use line style, widths, symbols and labels as redundant cues. Political adjacency colors need no data legend implying numeric/category meaning; explain map semantics if necessary.
5. Cartographic semantic style roles: water vs land, coastline vs international boundary, disputed/uncertain border treatment from qualified fields, river vs lake, capital vs city, elevation point, airport/port, selected focus and context. Restrained blue for water/hydrography is a conventional theme choice, not a universal legal standard. No blue on an arbitrary country implying sea; retain distinct fill/line roles. Label hierarchy distinguishes class/importance, designs for local scripts and font metrics; geographic names remain source-backed.
6. Read OGC Symbology Encoding as precedent for rules over features and symbolizers; no promise of XML/SLD import or OGC conformance. Our map style is typed, renderer-independent and explicit. Sequential/diverging encodings for magnitude remain consumer diagram concerns.

Draft native themes (proposed names/roles, not spec-fixed RGB or an implemented theme set):

| Theme | Land / countries | Water / linework | Typical uses |
| --- | --- | --- | --- |
| Outline | White/transparent or single solid fill | Fine contrasting coast/border | Country silhouette, editorial maps |
| Political Atlas | Muted qualitative country class colors | Pale neutral/blue water, clear classified borders | World and regional political maps |
| Physical Reference | Warm neutral land; no false elevation fill | Blue rivers/lakes, peak text/marker, subtle political context | Hydrography, selected elevations |
| Gazetteer | Neutral context, strong symbol/label hierarchy | Quiet coasts and borders | Cities, capitals, airports, ports |
| Locator | Muted context, clear selected feature accent | Minimal linework; visible focus | Insets and country context |
| Monochrome Print | Neutral/grayscale fills, non-color contrast | Line style, type hierarchy and symbols | Print and accessibility |

Layer order (default, explicitly overridable within coherent clipping/fill constraints): water/background -> land -> country fill (if requested) -> lakes/other water areas -> rivers -> coastlines and qualified boundary strokes -> point symbols -> label candidates and leaders -> frame, graticule/annotation overlays according to theme (grid may be beneath labels or features) -> legends/insets. Preset order must avoid covering lakes with country fill, doubling boundaries or mixing mismatched generalized layers. No false shaded-relief textures. Source-derived rank can select feature relevance and label priority, not guarantee fixed zoom thresholds or encode statistical values. Symbols in display units must not imply real footprint. Reference legend explains symbol/class/line styles only.

## 6. Capability and execution plan

SC03 source intake adds a specimen-oriented coverage report to the existing layer schema audit: actual classes, ranks, names/locale coverage, feature IDs and relation quality, MAPCOLOR field validation, source/coherent geometry variants, geographic examples present/absent by build product. Class-specific filters are admitted only after exact field checks. Baseline nine layers remain frozen; classified boundaries and tiny-country anchors are priority companions for high-quality political atlas; named physical/marine, admin1, ice and minor-island data require separate approval based on demonstrated specimen need. No broadening to raster or analytics. 

SC05 first vertical slices: world political/reference, regional reference/window, country silhouette/locator and point/path. SC06 extends to physical, gazetteer, ports/airports, polar/seam/grid and insets as supported; defer optional specimens until required capabilities pass. Ensure all nine layers contribute to at least one real render. A combined reference export exercises composition, but single-layer specimens isolate failure causes. Suggested fixture set:

| Fixture | Main witness |
| --- | --- |
| World political (S02), 800x500 & 2400x1500 | Natural Earth 1 and Equal Earth once admitted; country color index audit, classified boundaries/anchor availability, locale, no false area legend |
| Europe regional/window (S06/S11), 800x500 | Shared layer projection, country and city selection, lakes/coast coherence, parameterized conic vs alternate |
| Italy silhouette and Portugal locator (S07/S09), 240x160 & 800x500 | Isolated vs contextual extent, islands, visible focus, fit and clipping; no new areas for points |
| Central European water/peaks (S12/S13/S15) | Actual rivers/lakes, admitted elevation text/unit and source name coverage; no relief |
| Airport and port gazetteers (S16/S17), 800x500 | Filter semantics, optional code visibility, collision results; no routes |
| Pacific seam and orthographic locator (S19/S20/S24) | Recentering, discontinuity/horizon, no duplicates or off-map lines; independent inset transform |
| Polar outline and grid (S21/S23) | Correct domain, singularities, explicit geographic grid/scale rules; no claim to ice coverage |
| Fixed-detail comparison | Same region, output, frame, projection, layers, filters, theme, locale across Standard/Detail; visible benefit for coastline/islands and labels, size and performance |
| Consumer overlay interoperability | Externally resolved style/point/path can attach to IDs and use exactly the same projected clip/anchors; cartography does not implement external join, classification or statistical legend |

Capture resolved MapSpec, data/renderer version, output units and font metrics, source layer/feature counts, clip/label/color decisions, projection parameter/diagnostic receipt, SVG and optionally raster visual snapshots. Check semantic and geometry assertions before visual review; compare label coverage and legibility rather than treating pixel-perfect equality across fonts/platforms as an invariant. Add negative fixtures for missing companions, unsupported projection/extent, boundary/area mismatches, bad palette classes, missing localized name, all-clipped or ambiguous subjects. Snapshot qualification after actual code exists. No current render or measurements claimed.

## 7. References

- J. P. Snyder, [Map Projections — A Working Manual](https://pubs.usgs.gov/publication/pp1395), USGS Professional Paper 1395, especially suggested projections by mapped region (pp. 34ff.). Foundational guidance, not a v1 implementation list.
- [Natural Earth 50m cultural vectors](https://www.naturalearthdata.com/downloads/50m-cultural-vectors/), [50m physical vectors](https://www.naturalearthdata.com/downloads/50m-physical-vectors/), [10m cultural](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/), [10m physical](https://www.naturalearthdata.com/downloads/10m-physical-vectors/). See [source catalog](natural-earth.md) for admission status.
- Natural Earth source forum, [MAPCOLOR semantics](https://www.naturalearthdata.com/forums/topic/what-does-mapcolor-mean-in-ne_10m_admin_0_countries/) and [historical thematic codes](https://www.naturalearthdata.com/forums/topic/thematic-codes/). These explain intent; current exact source data is not verified by forum descriptions.
- C. A. Brewer, [ColorBrewer color scheme guidance](https://colorbrewer2.org/learnmore/schemes.html): qualitative vs ordered numeric palettes.
- [OGC Symbology Encoding](https://www.ogc.org/standards/se/): standard for styling digital feature/coverage data, not a mandatory political palette.
- [Architecture](architecture.md), [implementation and qualification](qualification.md).

Decision summary: separate subject/extent/projection/layers/theme/labels/frame; use specimens as presets with suitability and capability checks rather than rigid map subclasses; pure vector cartography only; external analytical encodings above Cartography; retain two app-build-selected resource products. No new resource layer, projection, API, palette or renderer is admitted by this conceptual wave alone.
