# Changelog

Releases are tagged from `VERSION` when a pull request that changes it is
merged; each release attaches the Standard and Detail packs with their
receipts. The waves are planned in [docs/qualification.md](docs/qualification.md).

## 0.7.0 (2026-12-26)

### Changed

- **Changed look:** the refined finish is the default of `MapResolver`, `MapDiagramEngine` and `cartography-map render`.
  `finish = .plain` (`--plain`) draws maps as in 0.6, byte for byte.
- In the refined finish the name of a highlighted area takes its place before the names of its neighbours.

## 0.6.0 (2026-12-26)

Maps without a style are the same as in 0.5.0, byte for byte.

### Added

- `DiagramRequest.style` draws a map in the colours of its document, light or dark
  ([docs/diagram-engine.md](docs/diagram-engine.md)). Colours that the map itself
  sets win. `MapResolver.colors` takes the same colours as `MapColors` without
  Swift-DiagramKit.
- `MapColors.fills` gives the classes of a political map, author areas and the focus
  a gradient or a pattern (`MapFill`, `MapTile`), as vectors in SVG and PDF. Areas
  whose colour stands for a number stay plain. `SVGRenderer.idPrefix` keeps the ids
  of several maps in one page apart. `DiagramStyle.fills` sets them by the names of the
  tile patterns in Swift-Color.
- `MapResolver.finish = .refined` (`MapFinish`) draws every map in a quieter look: Inter
  with its own pinned widths, larger names that keep off author lines, water in a soft
  blue on reference maps and neutral ground below data, a legend without a frame, and
  rounded corners for a map that fills its frame. `MapColors.refined` and `.refinedDark` are its light and dark
  colours; any other `MapColors` work too. `MapDiagramEngine.svg(for:pack:finish:)`,
  `resolve` and `artwork` take the finish, `cartography-map render` has `--refined` and
  `--dark`. The default stays `.plain` ([docs/declarations.md](docs/declarations.md)).

### Changed

- `MapDiagrams` needs Swift-DiagramKit 0.3.5 and Swift-Color 0.2.1. Swift-DesignTokens,
  Swift-Typography and Swift-Fonts are no longer among its packages.

## 0.5.0 (2026-12-24)

### Added

- Data maps: `MapRequest.data` draws one table of observations over the map, in
  thirteen types: `choropleth`, `bivariateChoropleth`, `densityContours`,
  `hexbin`, `boundingBoxes`, `gridContours`, `gridRaster`, `voronoi`,
  `valuedRoute`, `vectorArrows`, `spikes`, `proportionalSymbols` and
  `distanceRings`, with colour scales, legends and a receipt
  ([docs/data-maps.md](docs/data-maps.md)). This lifts the limit SC-D13.
- Projection `azimuthalEquidistant`, checked against d3-geo, and the extent
  `fitData`.

### Changed

- `Extent`, `ProjectionRequest` and `Projection.Profile` have new cases, so an
  exhaustive `switch` over them needs an update.

### Fixed

- Bounds that touch a pole without covering all longitudes no longer fail with
  a repeated position.

## 0.4.0 (2026-12-20)

### Added

- SC09 (#18): typed three-valued layer filters, a legend decoration, the
  twin-hemisphere extent and the presets S03, S04, S08 and S19.
- SC09 part 2 (#19): boundary companion layers (`admin0-boundary-lines`,
  `admin0-disputed-boundary-lines`) and region filters by continent, UN region
  and subregion.

### Changed

- New pack ids with the suffix `-r2`, because the packs now carry the region
  attributes and boundary layers.

## 0.3.0 (2026-12-20)

### Added

- SC08 (#15): release admission. API listings per module (`API/*.api`), the
  support policy in `docs/support.md`, and a release gate that checks
  `VERSION`, the engine version, the resolved dependencies and the notices.
- SC01b (#16): planar and spherical topology checks. `GeoJSONDecoder`
  rejects broken author geometry by default, and `cartography-pack verify
  --topology` checks the packs against the recorded Natural Earth findings.

### Changed

- Author polygons that fail the topology checks are now rejected instead of
  drawn.

## 0.2.0 (2026-12-20)

### Added

- `MapDiagrams` (#13): Swift-DiagramKit engine for maps, language `map`
  (`*.map.json`), SVG everywhere and PDF on Apple platforms.

## 0.1.0 (2026-12-20)

First release.

### Added

- SC01 (#4): geographic domain and GeoJSON, with the Natural Earth inventory
  (SC03).
- SC02 (#5): projection kernel modelled on d3-geo 3.1.2, and SC03 field-map
  admission.
- SC04 (#6): offline pack format `pack@1`, builder, Swift decoder and feature
  store.
- SC05 (#7) and SC05b (#8): map declarations, presets, resolver, scene and
  SVG; label policy, multilingual names, pinned metrics and placement.
- SC06 (#9, #10): detail comparison, level of detail, preset S12, airport
  labels, and the Natural Earth I, Albers, azimuthal equal-area and locator
  inset projections.
- SC07 (#11): the resource products `CartographyStandard` (1:50m) and
  `CartographyDetail` (1:10m) with pinned packs.
