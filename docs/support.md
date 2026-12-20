# Support, compatibility and version policy (SC08)

This page states what a Swift-Cartography release supports and what a version
number promises. `Tools/ReleaseAdmission/check_release.py` and
`Tools/APIAudit/api_audit.py --check` keep it in step with the code; both run
in CI.

## Platforms and toolchains

The manifest uses swift-tools-version 6.4 and Swift 6 language mode, so a
Swift 6.4 toolchain or newer is required.

| Host | Status | Checked in CI |
| --- | --- | --- |
| macOS 15 or later | supported: every product, SVG and PDF | Xcode 27.2: `swift test`, consumer isolation |
| iOS 18 or later | supported: every product, SVG and PDF | Xcode 27.2: build for the iOS Simulator (tests run on macOS) |
| Linux (glibc, Swift 6.4) | supported: every product; `MapDiagramEngine.render` reports `DiagramError.engine` because PDF needs CoreGraphics and CoreText, SVG works | `swift:6.4.3-bookworm`: `swift test`, release build, consumer isolation, pack verification, API listing |
| watchOS, tvOS, visionOS, Windows, Android, Wasm | not declared and not tested | no |

## Products

| Product | Use it for | Embedded data | Package dependencies |
| --- | --- | --- | --- |
| `CartographyCore` | coordinates, geometry, places, GeoJSON | none | none |
| `CartographyProjection` | projections, clipping, resampling, fitting | none | none |
| `CartographyNaturalEarth` | reading packs, your own `FeatureStore` | none | none |
| `CartographyMap` | map declarations, resolver, scene, SVG | none | none |
| `CartographyStandard` | the Natural Earth 1:50m pack | 7.5 MiB | none |
| `CartographyDetail` | the Natural Earth 1:10m pack | 41.3 MiB | none |
| `MapDiagrams` | maps in Swift-DiagramKit (language `map`) | Standard pack | Swift-DiagramKit 0.3.x |
| `Cartography` | umbrella over the code modules | none | none |

Nothing is downloaded at build or run time: the packs are SwiftPM resources,
checked against a compiled-in size and SHA-256 when opened. The release
assets carry the same packs for hosts that bring their own copy.

`MapDiagrams` is the only product with a package dependency. Through
Swift-DiagramKit an app also links Swift-DesignTokens, Swift-Typography,
Swift-Color and Swift-Fonts, which add about 3.0 MiB of resources (mostly font
files). The exact pins, licences and resource sizes are in
[`Data/ReleaseAdmission/dependencies.json`](../Data/ReleaseAdmission/dependencies.json).
Swift-DiagramKit is constrained to `.upToNextMinor(from: "0.3.1")`: before 1.0
a minor release may break API, so a new DiagramKit minor needs a Cartography
patch release that widens the range after its tests pass.

## What is stable

| Surface | Stable form | Recorded in |
| --- | --- | --- |
| Swift API | public declarations of the library modules | `API/<module>.api` |
| Map declarations | MapRequest JSON `schemaVersion` 1; preset id plus version (S01 v1 …); theme id plus version | [declarations.md](declarations.md) |
| Packs | format `swift-cartography/pack@1`; a pack id names one immutable data snapshot | [pack-format.md](pack-format.md), `Data/PackManifests` |
| Feature identity | `<namespace>:<source id>` (for example `natural-earth/admin0:1159320379`) for layers with a source id; geometry-only layers (land, coastline) are stable within one pack only | field maps in `Data/FieldMaps` |
| Diagram engine | language `map`, `*.map.json`, engine version `swift-cartography-<VERSION>+<pack id>` | [diagram-engine.md](diagram-engine.md) |

Not stable: the command-line tools `cartography-map` and `cartography-pack`
(flags and report text may change in any minor release), the exact bytes of
SVG output across releases, the text of error messages, and anything marked
internal or SPI. Output for the same release, pack and request is
deterministic.

## Version numbers

The library version is in `VERSION`; merging a change to it tags the release
and publishes the packs (`.github/workflows/release.yml`). The release gate
requires `MapDiagramEngine.engineVersion` to name the same version, so cached
diagrams are invalidated by every release.

Before 1.0 (now):

- **Patch** (0.2.x): bug fixes, documentation, a wider dependency range.
  `API/*.api` changes only in comments; packs and pack ids unchanged; output
  changes only where a bug is fixed, and the release notes say which.
- **Minor** (0.x.0): anything else, including new API, removed or changed
  API, a new pack id (new Natural Earth release or new conversion), a new
  pack format, or changed default rendering. Removals and changes are listed
  in the release notes from the `API/*.api` diff.

From 1.0 the usual semantic-versioning rules apply: removing or changing a
declaration in `API/*.api`, a declaration `schemaVersion`, a preset version
or the pack format needs a major release.

Rules that hold at every version: a preset or theme version never changes
meaning (a change is a new version, and the old one stays accepted or fails
with an error naming it, never "latest"); unknown fields, enum values and
duplicate keys are errors; a pack id is never reused for different bytes.

## Release candidate gate

A release PR changes `VERSION` (and `engineVersion`) and is merged only when:

1. every CI job is green: source inventory and pack reproducibility, pack
   verification, consumer isolation, D3 differential, Linux, Apple;
2. `api_audit.py --check` matches, and the API diff since the last tag is
   reviewed against the rules above;
3. `check_release.py` passes (version, dependencies, products, notices);
4. the owner has given the go for the release.

Known limitations of the current release are listed in
[qualification.md](qualification.md) (HOLD items) and in the reports under
`Reports/`, most recently [SC08](../Reports/SC08-release-admission.md).
