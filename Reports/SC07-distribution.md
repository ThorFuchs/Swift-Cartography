# SC07 — Distribution: two resource products, pinned packs, consumer isolation

Date: 2026-12-20. Targets `Sources/CartographyStandard`, `Sources/CartographyDetail`, loader `CartographyNaturalEarth/PinnedPack.swift`, tests `Tests/CartographyResourceTests`, consumer packages `Examples/Consumers/{StandardOnly,DetailOnly,CodeOnly}` with `Tools/Consumers/check_consumers.py`, workflow `.github/workflows/release.yml`.

## Products

| product | resource | bytes | gzip -9 | pin |
|---|---|---|---|---|
| `CartographyStandard` | `natural-earth-v5.1.2-standard-50m.scpack` + receipt | 7,867,389 | 3,115,638 | SHA-256 `4f9a28f7…ef0e4` |
| `CartographyDetail` | `natural-earth-v5.1.2-detail-10m.scpack` + receipt | 43,343,821 | 19,173,974 | SHA-256 `07a5e3f2…1b6d5` |

- The pack bytes, the receipt copy and `PackPin.swift` (id, size, SHA-256) are written by `build_pack.py`; `build_pack.py --check` rebuilds both profiles twice from the locked sources and fails if any committed resource, receipt or pin differs. The CI job `packs` now decodes and validates every feature of the committed resources.
- `CartographyStandard.pack()` / `CartographyDetail.pack()` read the bundled file, check size, whole-file SHA-256 and manifest id against the pin, then open it (`PinnedPackError` otherwise; a missing or altered file is an error, never a substitute). Release build on Linux x86_64: render of an 800×500 Alps map including load 0.11 s with Standard and 0.59 s with Detail, the same as opening the file by path (the section hashes are replaced by one file hash). In debug builds hashing Detail takes about 13 s; tests and apps should hold the pack.
- Both profiles share layer roles, namespaces, geometry kinds and edge models. Their property sets differ in two source fields only: `lakes names.variants.alias` exists only at 50m and `populated-places names.variants.LABEL` only at 10m (a test pins both).
- The `Cartography` umbrella stays data-free. `cartography-map` takes `--pack standard|detail|<file>`.

## Consumer isolation

`check_consumers.py` builds three packages that depend on this repository by path, runs them and inspects the build products (Linux `*.resources` or `*.bundle`, Apple `*.bundle`; SwiftPM's `Info.plist` is ignored):

| consumer | links | resource bundles found | resource bytes | run |
|---|---|---|---|---|
| StandardOnly | CartographyMap + CartographyStandard | CartographyStandard only | 7,889,394 | `natural-earth-v5.1.2-standard-50m`, South Africa SVG 11,997 B |
| DetailOnly | CartographyMap + CartographyDetail | CartographyDetail only | 43,367,766 | `natural-earth-v5.1.2-detail-10m`, SVG 58,307 B |
| CodeOnly | CartographyMap | none | 0 | author polygon, SVG 452 B |

Each bundle holds exactly its pack and receipt, byte-identical to the receipt's SHA-256. CI runs the check on Linux (job `consumers`) and on Apple (step in `apple`). No build plugin, no download at build or run time; SwiftPM still resolves the package's declared dependencies (Swift-DiagramKit and its graph) for every consumer, as for any SwiftPM package.

## Release assets

`release.yml` runs when a merged pull request changes `VERSION`: it verifies both bundled packs against their receipts, creates the tag and GitHub release, and attaches `natural-earth-v5.1.2-standard-50m.scpack`, `natural-earth-v5.1.2-detail-10m.scpack` and both receipts. There is no `VERSION` file yet; the first release (0.1.0) is a separate pull request after approval. Library versions and pack ids are independent; a new data snapshot gets a new pack id, old ids are never overwritten.

## Costs to know

- Every clone of the repository (also by SwiftPM for a Standard-only or code-only app) downloads both packs: about 22 MiB of compressed Git objects. Each regenerated pack adds the same again to the history, so packs change only with a new data snapshot.
- Detail is 43.3 MB, below GitHub's 50 MB warning and 100 MB limit for a single file.

## Still open (SC08)

Public API audit, version and support policy, license and attribution text in the bundles, first release.
