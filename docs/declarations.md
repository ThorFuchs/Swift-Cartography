# SC-R3 — Declarative cartography surface

Date: 2026-12-16. Status: proposed author-facing input contract, not implemented Swift, executable schema, data admission or rendered evidence. Extends [SC-R2 specimens](specimens.md) and [architecture](architecture.md); does not change the selected offline 50m/10m distribution or the pure-cartography boundary.

## 1. Design rule: geographic input is not a map

A geographic dataset describes **what exists where**. A map declaration describes **what to show and how to portray it**. A resolved planar scene is **the output** of applying that declaration to a qualified geographic snapshot. The same dataset can produce multiple specimens, and the same declaration can be resolved using either admitted build-selected data product. No mandate to include the map's data as inline JSON. Observations have one place of their own, the `data` member ([data maps](data-maps.md), since 2026-12-23); layers and styles stay free of value encodings.

| Contract | Owns | Does not own |
| --- | --- | --- |
| Geographic domain | Typed WGS 84 point/path/area, feature identity, names, provenance | Projection, labels, styles |
| Catalog/inputs | Named layer datasets, immutable feature records, capabilities, coverage, snapshot and source locks | Map intent or pixel coordinates |
| MapRequest | Sparse author request, preset selection/overrides or explicit map | Decoded provider objects, renderer handles |
| MapSpec | Complete, typed, immutable, expanded declaration | Live data loading, renderer-specific objects |
| ResolvedMap | Actual source IDs, transform/frame, selected geometry, labels and scene, diagnostic receipt | Consumer statistical scales |

Proposed architecture:
```text
bound CatalogSnapshot + named author inputs
                     |
MapRequest -> expand/normalize -> MapSpec
                     |
         validate + resolve + project + compose
                     |
         ResolvedMap + diagnostics + receipt
                     |
       SVG/native adapter; consumer chart overlay
```

All names in this document and JSON examples are candidate v1 spellings, to be frozen only after executable review. Prefer native Swift value types and enums with validated construction; a thin explicit Codable adapter can express the same tagged unions in JSON. No forced dependence on an Apple UI framework, generic scripting, a macro/result-builder, raw GIS attribute names or a JSON document in native use. No second semantics in a future document DSL.

## 2. Geographic data contract

The provider or imported inline input supplies typed geographic features, not preprojected shapes. Geometry remains independent from a feature: the same shape can correspond to different semantics; the same catalog feature can have distinct qualified representations, subject to detail/worldview. Keep the practical Rhoe-Graphics Place distinction.

| Domain type | Essential properties | Validation / meaning |
| --- | --- | --- |
| GeoCoordinate | longitude, latitude (degrees, WGS 84) | Finite; longitude normalization and latitude bounds; no ambiguous x/y or radians. |
| GeoPoint | coordinate | Zero-dimensional point, not a physical footprint or drawn symbol. |
| GeoPath | ordered coordinates, edge model, open/closed state | At least minimum valid vertices; coordinate-linear vs great-circle explicit; closed path not automatically a filled area. |
| GeoRing / GeoPolygon | closed shell and explicit holes, edge model, interior semantics | Qualified finite profile, seam/pole topology; ring role independent of screen winding. |
| Place | empty, earth or finite multipolygon geometry | Geographic region as in architecture, never a synonym for name, point or bounding box. |
| GeoBounds | west, south, east, north, longitude mode | Explicit normal/antimeridian/full-longitude interval; bounds are directional coverage, not a polygon predicate. |
| GeoGeometry | point, multipoint, path, multipath, place, qualified collection | Tagged union; preserve dimension and edge convention. |
| FeatureRef | kind plus a qualified identity (FeatureID or namespace/value alias) | Exact typed lookup; no fuzzy name resolution, ISO alias not a sovereignty assertion. |
| GeoFeature | stable FeatureID, kind, geometry variants, NameSet, typed attributes, references/relations, provenance | Geometry may be absent; optional fields not guessed; unknown normalized class retained separately as raw source value. |
| GeographicDataset | dataset ID, role, geometry kinds, feature sequence/query handle, snapshot/provenance, capabilities, coverage | Runtime immutable view; provider-neutral named roles, not a shapefile or provider field name. |
| CatalogSnapshot | snapshot ID/hash, role-to-dataset mapping, aliases, worldview, scale/profile, coverage | Bound by caller or selected resource product; no network or dynamic profile switch. |

JSON wire geometry convention (proposal): a coordinate is a two-element [longitude, latitude] array of degrees, altitude not admitted by this wire profile. Tagged geometry e.g. {"type":"point","coordinate":[11.576,48.137]} and {"type":"path","edge":"greatCircle","closed":false,"coordinates":[[11.576,48.137],[13.405,52.52]]}. A place's finite wire form uses {"type":"place","polygons":[{"shell":{...},"holes":[...]}]} with explicit ring coordinates, edge and interior; empty and earth are separately tagged cases. Polygon wire details must be frozen with finite-geometry admission; do not accept raw arbitrary GeoJSON as MapSpec (use its explicit codec). No buffer/union implementation presumed.

### 2.1 Required layer role catalogue

A dataset role identifies semantic geography, not a styling recipe. The decoder normalizes known source classes; optional attributes are exposed only if admitted after the original source-schema audit. "Required geometry" describes expected dataset content, not a promise every catalog record has usable geometry or every locality is covered. Baseline means both Standard and Detail must carry the nine roles, not that every optional property is present at both resolutions.

| Role (candidate token) | Geometry | Geographic properties available to the map after admission | Typical intrinsic drawing / label options |
| --- | --- | --- | --- |
| countries | Place | feature ID, admin/map-unit kind, names, alias IDs (ISO etc. where valid), sovereign/admin relations, label anchor/ranks, color-class indices, political classifications | Fill/outline, optional political palette, names/abbreviation, focus highlight |
| populatedPlaces | GeoPoint | names, admin relations, capital status and known place class, rank/importance, optional source population estimate metadata | City/capital symbols, names or qualified short names, rank-based selection |
| land | Place | provenance, generalized land geometry, optional identifiers/class | Neutral land fill or outline; no invented land-cover classes |
| coastlines | GeoPath | line class/provenance | Coast stroke, no assumption every segment has a name |
| rivers | GeoPath | feature class, names where supplied, rank, optional verified source width hint | River/lake centerline appearance and names; no numeric discharge encoding |
| lakes | Place | waterbody class, names, rank | Lake/reservoir fill and stroke, names |
| elevationPoints | GeoPoint | name, elevation (value/unit/datum if known), rank, class | Peak/spot-height marker, name and/or height text; no contour/DEM |
| airports | GeoPoint | class, name, optional validated IATA / separately verified ICAO / GPS code, rank | Airport symbol, name or available codes; no operations/routes |
| ports | GeoPoint | class, name, rank, admitted code if any | Port symbol, name; no assumption of UN/LOCODE coverage |
| boundaries (companion) | GeoPath | classified line, worldview, related feature references where known | International, disputed and other qualified line treatment |
| tinyCountryAnchors (companion) | GeoPoint | linked feature ID and anchor provenance | Country label or explicitly styled locator symbol, not fabricated area |
| admin1, physicalLabels, marineLabels, minorIslands, ice (optional) | Typed per admitted dataset | Typed relations, names, class and coverage | Specific extended specimens, never baseline by implication |

A water background is generated paint, not a mandatory ocean polygon dataset. Graticules and declared geographic reference parallels are generated decorations, not catalog feature layers. Separate nongeographic screen annotations from geographic point/path/area overlays.

### 2.2 Author-supplied datasets

Hosts bind named immutable inputs independently of the declaration: an inline or decoded array of qualified features (with scoped stable IDs, explicit geometry and optional names) or a bounded feature view implementing the same query interface. A MapRequest references these input IDs; optional fixture JSON contains a sibling input manifest (id + features; each with id, kind, geometry and optional names.original), not a URL download instruction. This simplified author manifest is an example binding format, not a frozen provider codec. An author may supply just a point/path/Place and use no catalog. Data-free integration must not require the Natural Earth module. No arbitrary provider queries or SQL in MapSpec.

Properties of author features remain typed and geographic (identity, names, kind, geometry, admitted attributes). External data observations stay with the diagram engine, which may hand the map an explicit resolved paint or graphics overlay—not a value-to-style mapping expression.

## 3. Declaration surface

Two entry forms use the same schema; schemaVersion is the request format version, separate from API, resource snapshot and preset versions.

- Explicit: MapRequest(schemaVersion, subject, extent, projection, ordered layers, frame, theme, labels, decorations, insets, ...).
- Preset: MapRequest(schemaVersion, preset:{id,version}, subject/extent parameters, frame, and explicit overriding fields). Same names and types, no alternate renderer.

Required after expansion: valid subject, extent, projection request, ordered layer list (possibly empty for grid-only/author-only), frame, focus mode, theme, label policy, decorations, no insets default. Empty is a deliberate value. The caller supplies immutable inputs/context, and optionally expects particular snapshot/worldview before resolve. Defaults controlled by version; no unversioned "latest" preset or palette for persisted maps.

| MapRequest / MapSpec field | Type / values (draft) | Default rule / meaning |
| --- | --- | --- |
| schemaVersion | positive integer | Required on wire (1 for this draft); reject unknown major versions. |
| preset | PresetRef {id:S01…S27, version:1} | Optional; expands into fields and capability rules. Stable human-facing display name not an ID. |
| subject | Subject (see §4) | Explicit or preset supplies world/parameter. A country preset requires a country reference. |
| extent | ExtentPolicy (see §4) | Preset-appropriate; explicit free map must declare fit/view; never infer country from locale. |
| focus | FocusPolicy (none / isolate / highlight) | Preset or none. Changes portrayal/selection, not fit or projection. |
| projection | ProjectionRequest | Automatic (resolve by declared goal and extent) or explicit parameterized projection. |
| layers | ordered [LayerSpec] | Full replacement if present; omit = preset stack; explicit [] = none. |
| frame | FrameSpec {width,height,unit,padding} | Positive finite dimensions; unit pt or px, no implicit conversion; padding in same unit. Required for top-level output; inset frame derived. |
| theme | ThemeRef {id,version} | Named versioned style; can refine individual layer styles without overwriting geometry. |
| labels | LabelPolicy | Explicit defaults from theme/preset; locale independent from worldview. |
| decorations | ordered [DecorationSpec] | Optional explicit complete list; defaults supplied by preset/theme. |
| insets | [InsetSpec] | Default []; independent child projections/layout. |
| catalog | CatalogConstraint {snapshotID?, worldview?} | Optional expectation on caller-bound provider, not a resolver for online data or 50m/10m selection. |
| generalization | GeneralizationPolicy {maxDeviation?, unit?} | Optional bounded output-space simplification/resampling tolerance within admitted geometry rules; cannot fetch different provider scale; keep shared boundaries coherent. |

Use host/context for font metrics, render target, provider handle and execution limits; these are not serialized into the user spec as arbitrary objects. Receipt records actual font/engine/snapshot IDs and effective rules. An author-facing map may leave snapshot unconstrained, but a reproducible document/export pins or records the exact resolved input and version configuration.

### 3.1 Expansion/override rules

1. Validate schema version and finite bounded input; if present load exact preset ID/version. Reject provided unknown field/enum, duplicate JSON object keys, unknown unit or unsupported schema; no passthrough that silently changes map semantics.
2. Build complete MapSpec from preset/default contract plus explicitly present top-level fields. Replacement of a structured field is atomic; fields within a supplied value use that value type's own documented defaults, not inherited deep merges. Lists are complete replacements; order is semantic. No merge-by-index. An editor can first expand preset then edit individual layer by its ID; native builder conveniences must generate identical MapSpec. JSON null is not a reset operator; use omission, empty list or explicit mode (e.g. labels off).
3. Preset supplies applicability and required subject/extent parameter constraints; an intentional override can change presentation even to a different layer stack, but cannot contradict a subject type required by the chosen preset. Required capabilities are recalculated from effective spec and preset invariants, not every optional/default layer removed. No hidden re-insertion of an omitted layer. To request an arbitrary incompatible composition omit the preset or use S11.
4. Validate dataset capabilities and references before geometry work; choose actual projection and resolve styles/labels; persist complete expanded and resolved forms and diagnostics. Missing optional field may use documented noninventive fallback; missing required data/feature, invalid geometry/projection or unsupported requested operation is HOLD/error. No silent default substitution.

## 4. Subject, focus, extent and projection

These are the most important distinct values. Subject says what is the focus; extent defines the sightline and clip; focus says how subject differs from context; projection defines coordinate mapping. A viewport fit is not a geographic filter.

| Subject.kind | Properties | Meaning |
| --- | --- | --- |
| world | none | Earth, not a particular country entity. |
| features | refs: nonempty [FeatureRef] | Resolve identified features with exact semantics; multiple disconnected components retained. |
| bounds | bounds: GeoBounds | An author-selected geographic interval as subject, not a statistical region or country list. |
| geometry | geometry: GeoGeometry | Explicit user-supplied subject, point/line/Place as qualified. |

FeatureRef wire: {"kind":"admin0","namespace":"iso3166-1:alpha2","value":"DE"} or {"kind":"airport","namespace":"iata","value":"MUC"} (aliases illustrative and resolved against admitted typed crosswalk). Canonical stable ID uses namespace "featureID" with qualified value. Ambiguous/missing/out-of-scope alias is a typed result, never choose first match. City names alone are not suitable references. No provider-specific column names on the surface.

| Extent.kind | Properties | Meaning/constraints |
| --- | --- | --- |
| world | none | Full Earth requested; projection must show declared full domain. |
| fitSubject | none | Fit all visible qualified subject geometry with frame padding; degenerate point fit requires explicit extent/radius, not divide by zero. Cropping/hidden subject needs diagnostics and explicit clipping intent. |
| bounds | bounds:GeoBounds | Explicit geographic region; clip/select accordingly within finite qualified profile. Handles antimeridian and full longitude explicitly. No naïve min/max longitude. |
| fitData | none | Frame the data layer with a margin ([data maps](data-maps.md)); an error without one. |
| fitLayers | layerIDs:nonempty list | Fit selected geometry of named effective layers; data selection before fit (no circular viewport dependent filters). |
| hemisphere | center:coordinate | Centered geographic hemisphere; relevant for orthographic; consistency with projection center must be checked. |
| angularCap | center:coordinate, radiusDegrees | Geographic angular cap under declared computation profile; explicitly limited radius. No claim of exact physical distance. Cap clipping admission required. |

GeoBounds wire: {"west":170,"south":-25,"east":-170,"north":10,"longitudeMode":"crossesAntimeridian"}; ordered ordinary intervals use "normal"; "allLongitudes" uses canonical -180/180 edges. Validate finite [-180,180] coordinates and latitude bounds, no guessing west/east wrap; geographic bounds clipping requires qualification, and holes/clipped multipolygons retain topology.

Focus.mode:
- none: no extra subject emphasis.
- isolate: show subject geometry only in designated focus layer(s); other layers are independently selected. For a country outline preset, only selected country area is in its layer. This is not a general polygon-intersection/masking promise for rivers or other countries.
- highlight: retain contextual layers and apply explicit focus style to matching subject feature IDs or explicit author geometry. Use related label anchors only when admitted. No numeric classification.

Layers can request selection "subjectOnly" to match resolved IDs or explicit author features; a geometry subject without ID can be drawn as a subject source (not inferred membership of all features). Membership of cities within a country can be typed admin relation, or an explicitly qualified spatial predicate; never infer it from overlap with viewport.

### 4.1 ProjectionRequest

Use an enum with associated values, not dozens of nullable properties on one record. Parameters in geodetic degrees unless stated otherwise. Model is an admitted named computation profile, initially spherical where documented; no implicit ellipsoidal metric claim. Every explicit setting is persisted; supported projections only, with validated ranges and clip behavior. Frame fitting is distinct.

| kind | Properties | Caveat |
| --- | --- | --- |
| automatic | goal: reference / equalArea / conformal / globe / centeredDistance; optional center hint | Resolver consults geographic view/extent, suitable admitted profiles; record selected kind and every parameter. If no supported match, error, not silent fallback. SC06 admits `equalArea`: world → Equal Earth; a view beyond ±85° → azimuthal equal-area on the pole; centred beyond ±60° → azimuthal equal-area on the view; wider than 200° → Equal Earth on the view; centred between 15° and 60°, on one side of the Equator and at least as wide as tall → Albers; otherwise azimuthal equal-area on the view. |
| naturalEarth1, equalEarth, equirectangular | centralMeridian (default 0); admitted model | Full-world profiles; equirectangular for grid/debug/simple view. |
| orthographic | center: coordinate; optional rollDegrees | Exactly one visible hemisphere; horizon clipping. |
| albers, lambertConformalConic | center/centralMeridian/originLatitude represented as center coordinate; standardParallels [two degrees]; optional roll if qualified | Valid conic parameters and geographic domain; suitable regional fit, not every extent. SC06 admits `albers` as {standardParallels?, centralMeridian?}: omitted parallels sit one sixth of the view's latitude span inside its edges, an omitted meridian is the view's centre; whole-world extents are rejected; parallels symmetric around the Equator fall back to cylindrical equal-area (as d3). |
| azimuthalEquidistant | center: coordinate | Admitted with the data maps: true distances and directions from the centre on the sphere; clipped at 170° from the centre, at 90° for a hemisphere extent. |
| azimuthalEqualArea | center: coordinate | Admitted in SC06: Lambert azimuthal equal-area for polar and regional maps; clipped at 170° from the centre (d3's 180° − 1e-3 inverts polygons that enclose the antipode), at 90° for a hemisphere extent. |
| mercator | centralMeridian, maxAbsLatitude (required) | Explicit finite clipping limit; incompatible with full world extent unless declared clipped bounds. |
| polarStereographic (later) | pole, centralMeridian, admitted parameters | No support until qualified. |

Do not surface unbounded EPSG strings or arbitrary user transform code in v1. All layers share geographic transform, seam/horizon, extent and frame. Warn on poor suitability vs reject impossible domains; an explicit override must not secretly change stored projection. Geographic orientation (e.g. roll) is part of projection, not SVG transform after clipping.

## 5. Layers: the central composition unit

LayerSpec = id + source + selection + filter (optional) + requirement + portray/style + labels. A layer binds one semantic dataset, subject geometry or named author input. Same dataset can be requested twice (e.g. cities neutral and capitals highlighted); layer IDs unique; duplicates/overdraw are author intent but diagnostics may identify conflict.

| Property | Type / default | Semantics |
| --- | --- | --- |
| id | nonempty stable string | Unique per map. Used for order, overrides, fit and diagnostics. |
| source | tagged union {"kind":"catalog","role":"countries"}; {"kind":"input","id":"…"}; {"kind":"subject"} | Joins bound registry/catalog; subject source yields selected subject geometry (not a dataset scan). Missing source explicit. |
| requirement | required / optional (default required) | Missing required role/capability holds render; optional absent layer diagnosed and omitted. No hidden alternate source or scale. |
| selection | all / subjectOnly (default all) | Distinguish feature set from clipping; subjectOnly uses exact feature matches in this dataset, not geometric intersect. |
| filter | bounded typed Filter expression; default all | Intrinsic geographic class/identity/rank/relations; see below. |
| portrayal | area / line / point / labelOnly, or autoFromGeometry where admitted | Must be compatible with geometry. Subject on mixed geometries may need separate portrayals. No point-to-area promotion. |
| style | role-driven theme style, optional explicit LayerStyle overrides | Draw attributes only; static color, size, width, opacity, dash, marker, focus override. |
| labels | LayerLabelPolicy (default inherit) | No labels, automatic name, explicit label fields and placement constraints; see §6. |

Order is bottom to top for feature marks. Global label placement happens once over eligible layers with reserved regions and collision choices; labels are a separate common pass, not uncoordinated paint on each layer. Decoration stage has explicit background/grid/foreground order. A layer with only labels uses valid source anchors (not arbitrary Place centroid). Empty selection with required source is not equivalent to missing data; report counts, and if no meaningful fit/output remains, diagnose.

### 5.1 Typed geographic filters

Use bounded, pure predicates over normalized catalog semantics. No arbitrary property paths, regex, code, unsourced numeric cutoffs or SQL. Draft first operations:

Admitted in SC09 ([report](../Reports/SC09-filters-legend-hemispheres.md)): `ids`, `featureClass`, `capitalStatus` (national, nationalAlternate, regional, none), `rank`, `adminWithin` with `relation: direct`, `intersectsBounds`, `and`, `or`, `not` (at most 6 levels, 64 operations). `withinSubject` and `relation: descendant` stay unsupported.

| op | Properties | Notes |
| --- | --- | --- |
| ids | refs:[FeatureRef] | Typed exact ID lookups. |
| featureClass | values:[QualifiedClass] | Values scoped to role/kind, admitted vocabulary; unknown diagnosed. |
| capitalStatus | values:[national, regional, other admitted status] | Only populatedPlaces; distinguish administrative status, no name guessing. |
| rank | maxRank:integer, rankKind: normalizedImportance | Optional audited ordinal where smaller number is more important; no assumed equivalence of NE raw ranks across layers/scales. Unknown values do not pass an explicit threshold unless policy states inclusion. |
| adminWithin | ref:FeatureRef, relation:direct/descendant | Qualified relation/crosswalk, not spatial bounding box; descendant only through admitted hierarchy. |
| intersectsBounds | bounds:GeoBounds | Bounded geographic predicate with explicit geometry/profile; index candidates alone insufficient. |
| withinSubject | mode:pointInside/geometryWithin | Optional capability after independent geographic predicates qualified; no planar screen test. |
| and / or / not | terms or term | Bounded depth/count, deterministic evaluation. |

Missing/unknown input classification has three-valued internal result; it is not true under not. Exclude unknown by default and report counts (strict per required filter capability). If role lacks the requested audited field/filter capability, reject required layer, diagnose optional layer removal. No generic population/GDP gradient, radius computed from a measure, external table join, or aggregation in this vocabulary. Point rank filtering is selection for cartographic legibility, not a numerical chart encoding.

## 6. Theme, label and decoration properties

A theme is a versioned semantic role table with optional cartographic political color assignment. Candidate themes from SC-R2: outline, politicalAtlas, physicalReference, gazetteer, locator, monochromePrint. Use names only after admission. Static custom style overrides are explicit, not dynamic data. No hardcoded atlas colors in geometry or provider. Unit is frame display unit for marker/strokes/text; not geographic metre. Wire paint values use sRGB hex (#RRGGBB and separate opacity), a qualified semantic token or the literal "none"; transparent paint uses explicit opacity. Initial marker shapes are circle, square, triangle and admitted symbolic roles. Proposed surface:

| Type | Properties |
| --- | --- |
| LayerStyle | fill (paint/none), stroke (paint/none), strokeWidth, dashPattern, opacity, marker ({shape,size,fill,stroke,strokeWidth}), focus ({fill,stroke,...}), coloring (neutral / politicalClasses with admitted class scheme and palette ref) |
| ThemeRef/definition | id/version, role defaults, semantic paints, label role typography, optional atlas palettes (named versioned class -> paint) |
| LabelPolicy | mode:on/off, locale (BCP 47), fallbackLocales (ordered), nameForm:normal/short/formal, density:low/normal/high, optional font descriptor and collision padding; name resolution and font metrics per architecture |
| LayerLabelPolicy | mode:inherit/off/on, fields (ordered label tokens), placement: auto/point/area/lineAnchor as admitted, priority role, optional static font/color/halo overrides; global off wins |
| LabelField | name, shortName, elevation, iata, icao, gpsCode, qualifiedSourceCode, or staticText token if supplied by author; validate per role and available metadata |
| DecorationSpec | type-tagged graticule (longitudeStep/latitudeStep, optional ticks), neatline, title (text), attribution (source policy), symbolKey (reference roles), scaleBar (reference location/metric/units), northIndicator (reference location), geographic annotation (coordinates/feature reference), screen annotation, explicit reference parallels |
| InsetSpec | id, normalized rectangle [x,y,width,height] in parent **content frame** units [0,1], child MapRequest, optional border/connector | 

SC06 admits one narrow inset form ahead of InsetSpec: the decoration `locatorInset {corner: topLeft|topRight|bottomLeft|bottomRight (default bottomRight), diameter (default 120, ≥ 40), margin (default 10)}`. It draws an orthographic globe centred on the view (water, land or else countries, the view's outline, the globe edge), only for window extents (bounds, fitSubject); diameter plus margins must fit within half the frame. A view smaller than 4 output units on the globe is marked by a point. The disc is a hard obstacle for label placement. General InsetSpec (child MapRequest in a normalized rectangle) stays on hold.

How a map is finished belongs to the resolver, not to the declaration: `MapResolver.finish` is `refined` (default) or `plain`, the look up to 0.6. The refined finish keeps what a map shows. It uses Inter, no dark outlines and larger names; on a map with a data layer land is grey and water has the colour of the page. `MapResolver.colors` gives it its colours, by default `MapColors.refined`, for dark pages `.refinedDark`. A layer style in the map still wins. In proportional symbol maps the smallest values stay visible as dots of radius 2.4, so below that size the area no longer stands for the value.

Layer labels with ["name","iata"] use name then code separated by theme's declared formatter; skip absent optional code and diagnose, no stray separators or fake code. Elevation formatting requires admitted value/unit; do not convert absent datum to precision claim. Global label mode off suppresses layer labels; decorations/title unaffected. Font family fallback and exact metrics recorded; strings localized only from catalog/explicit author text. NameForm is language-independent and labels never identity.

A decoration requiring metric validity (scale bar, equidistance ring) must be gated on actual metric model and region; default scale bar omitted unless qualified. North indicator valid only at declared location/orientation. Geographic annotations undergo shared projection and clipping, screen annotations do not. Insets have independent subject/extent/projection/layers/theme; inherit bound input/catalog constraints and output unit unless explicitly narrowed. Child frame derived from normalized parent content rectangle and padding policy (child omits frame; conflicting explicit child frame invalid). Inset reserved region participates in parent label placement. Bound inset count/depth (initial one level); do not introduce general layout DSL.

Color classes mean adjacency distinguishability, not political group membership or numeric data. Color palette is source-validated, stable between crops, and reported; missing class explicit fallback or warning. The map can display focus color, capital/port class, geographic code or elevation text while consumer diagram engines still exclusively own arbitrary measured and category-based encodings.

## 7. Specimen-to-declaration mapping

Every S01–S27 is a map recipe, not an independent dataset type. Required parameters below exclude ordinary frame/output context. "Typical roles" are a default stack, not automatic mandatory ingestion. See [specimens](specimens.md#3-specimen-atlas) for projection suitability and companion gates; actual preset registry/version values require implementation.

| Preset | Author parameters beyond frame | Typical roles | Per-specimen important properties |
| --- | --- | --- | --- |
| S01 World outline | optional projection, theme | land, coastlines | stroke/fill, graticule |
| S02 Political world | optional locale, palette | land, countries, lakes, coastlines, optional boundaries/anchors | class coloring, country labels, worldview |
| S03 World capitals | optional locale, classification | land, countries, populatedPlaces | capitalStatus filter, symbol, label density |
| S04 World cities | rank/label density optional | land, countries, populatedPlaces | maxRank, marker size, names |
| S05 Continental | explicit subject bounds/features or supplied region | land, countries, populatedPlaces | region extent, layer selection, conic/azimuthal |
| S06 Regional reference | bounds (or qualified feature/geometry subject + fit) | land, countries, lakes, rivers, populatedPlaces | region filter, projection parameters, name density |
| S07 Country outline | country FeatureRef | countries subjectOnly | isolate, fitSubject, fill/stroke, optional name |
| S08 Country gazetteer | country FeatureRef | countries, populatedPlaces | relation filter, capital/city class, rank, optional water |
| S09 Country locator | country FeatureRef + context extent | land, countries, optional coastline | highlight, focus paint, context and inset |
| S10 Island/archipelago | feature with Place geometry or bounds | land, countries, coastlines, optional populatedPlaces/ports | seam, fit/bounds, all components; minor-island companion if needed |
| S11 Arbitrary window | extent and explicitly selected layers | any admitted roles and inputs | independent ordered stack, choose projection or automatic goal |
| S12 Physical reference | regional bounds/subject | land, coastlines, lakes, rivers, elevationPoints | physical theme, peak/elevation label option |
| S13 Hydrographic reference | region | land, rivers, lakes | intrinsic hydro class and rank, river width style not discharge |
| S14 Lakes | region | land, lakes, optional rivers | waterbody type, fill/stroke, labels |
| S15 Peaks | region | land, elevationPoints | rank/height text, size, optional outline |
| S16 Airports | extent | land, optional populatedPlaces, airports | class/rank, marker, lookup/label field IATA if present |
| S17 Ports | extent | land, coastlines, ports | class/rank, marker, name |
| S18 Coastal | extent | land, coastlines, ports | coastline, optional water/marine labels |
| S19 Hemisphere | center; subject may be optional feature focus | land, coastlines, optional countries | orthographic, hemisphere, optional roll |
| S20 Pacific centered | extent or world + central meridian | land, countries, coastlines, optional cities | seam recentering parameters |
| S21 Polar | cap or explicit polar bounds and pole/center | land, coastlines | azimuthal, graticule, optional ice |
| S22 Distance centered | center + finite extent/cap | land, countries, optional origin marker | AEQD; distance rings only after metric admission |
| S23 Geographic grid | extent + projection | optional land/coastlines | longitude/latitude step, clipping, reference lines |
| S24 Locator inset | parent map + child subject/context | parent stack + child land/countries | inset rect, independent child projection and focus |
| S25 Admin1 atlas | subject country/region | countries, admin1, cities | admin1 capability and parent relation |
| S26 Physical/marine names | world/region | land, physicalLabels/marineLabels, rivers, lakes as desired | label role/anchors, companion coverage |
| S27 Polar ice | polar extent | land, coastlines, ice | explicit ice class and polar projection capability |

Suggested progressive authoring: a top-level MapRequest(preset:S07, subject:DE, frame) should be enough for a basic country outline; MapRequest(preset:S11, extent, projection, layers, frame) enables custom maps. Author declared modifications to a preset expand once and save; API conveniences may compose a ref from an ISO code but must explicitly specify identity namespace and kind. Never store a computed SVG as the canonical source declaration.

## 8. Example corpus and Swift-facing intent

[SC-R3.json](../Examples/MapDeclarations/SC-R3.json) contains illustrative language-neutral requests plus a small synthetic author point/path input. The surrounding examples collection is a readable fixture envelope (id, description, optional inputs, request), not the MapSpec wire format. It includes compact presets and explicit maps with feature references, typed filters, layer styles, label selections, projection parameters, frame/inset and data-free author inputs. IDs/codes are requested lookup inputs, not verified NE record IDs; named layers/families do not assert source capability. The draft cannot be rendered yet.

Illustrative native surface (not compilable API until SC01/SC05 definition):
```swift
let request = MapRequest(
    preset: .countryOutline(version: 1),
    subject: .features([.admin0ISOAlpha2("DE")]),
    frame: .init(width: 720, height: 480, unit: .pt, padding: 24)
)
let spec = try presets.expand(request)
let result = try engine.resolve(spec, context: boundContext)
let svg = try svgRenderer.render(result.scene)
```
The resolver owns geographic validity and catalog binding; the SVG adapter only draws resolved geometry/labels. There is deliberately no function like drawGermany() or country-specific subclass, no dictionary of every city keyed by name, and no dynamic expression engine. A future result-builder or RawDoc adapter should compile to the same typed declaration and validation.

## 9. Qualification and next implementation decisions

SC01 establishes geometry, IDs and admitted domain profile; SC03 maps real role properties/aliases/capabilities and field coverage; SC04 binds immutable catalogs. SC02 qualifies projections before they can be selected. SC05 implements one source-independent MapRequest/MapSpec resolver, exact preset expansion, ordered layer plan, label policy, scene and first vertical slices. SC06 extends presets, projection combinations, style/layout features and companion capabilities with evidence, not by proliferating types.

Acceptance fixtures:
- Decode/encode equivalent typed requests to stable canonical form (schema version and explicit defaults, preserve order, reject unsupported unknown values, duplicate keys and nonfinite numbers). Native and wire produce same semantic plan. Check repeated preset expansion, explicit empty lists, replacement not merge, missing parameters and version mismatch.
- Layer role/geometry mismatch, missing required vs optional role, missing/ambiguous ID, unknown normalized class, unavailable rank/capital/filter field, missing label/code fallback, and source coverage reports. Stable IDs used for joins. No silent hidden source/profile changes.
- Subject/extent independence, disconnected country fit, viewport clipping vs membership, degenerate point fit, antimeridian bounds, full world vs orthographic constraint, invalid projection, fixed parameters and frame/padding. Explicitly diagnose unsupported mask/cap/geographic predicates.
- Validate color/style units and geometry-compatible markers, stable palette class, global label off, repeated source layers and deterministic ordering, metadata-only elevation/code labels, parent/inset independence, font metrics and collision receipts.
- Pair every fixture with projection/capability requirement and expected structural outcome; distinguish a parsed declaration, successful resolve, rendered output and visual admission. Examples currently documentation-only, not an implemented parser/test suite.
- Run a common MapSpec with separately built Standard and Detail consumers; actual snapshots and output diagnostics differ, semantic API does not. Run the synthetic author-feature example with no bundled catalog. Ensure external analysis can consume a read-only transform/feature-geometry/anchor interface without chart data types in Cartography.
- No new third-party dependencies, provider data import, plan to ship raster, or statistical chart encoding introduced by SC-R3. Exact source field coverage, schema/preset versions, typography and visual defaults, optional companion admissions, metric/clip capability, codec and Swift API naming remain to be qualified.

Decision summary: one typed declarative surface, two authoring entry forms, finite geographic input protocol, normalized dataset roles, separable subject/extent/projection/layers/style/labels/layout, bounded typed filters, deterministic preset expansion and versioned resolution. A request is not a renderer or a data artifact. 
