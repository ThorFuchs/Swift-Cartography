# SC04: Offline catalog

Date: 2026-12-20. Status: SC04 deliverables implemented and measured; release packaging is SC07.

## What exists

- **Format** [`swift-cartography/pack@1`](../docs/pack-format.md): a manifest with provenance and section SHA-256, a deduplicated string table, one block per layer with a feature offset table (lazy access) and a sorted name index. Lossless: coordinates keep their source bits.
- **Builder** `Tools/NaturalEarthPack/build_pack.py` (standard library only). It verifies every source file against `Data/SourceLocks/natural-earth.json`, applies `Data/FieldMaps/`, groups and excludes exactly as the SC03 decisions say, and fails on anything undeclared: an unmatched field, a guard rule, an undeclared sentinel or overflow, a duplicate ID without a grouping decision, or a ring that degenerates. An independent reader round-trips every pack bit for bit before it is written.
- **Decoder and store** `CartographyNaturalEarth` (Swift, no platform crypto, Linux and Apple): `NaturalEarthPack` (validated open), the provider-neutral `FeatureStore` protocol, typed `CatalogFeature` / `PropertyValue` / `CatalogGeometry` (built with the CartographyCore constructors), identity lookup and NFC name lookup.
- **CLI** `cartography-pack verify` decodes everything and checks it against the receipt (CI job `packs`).
- **Receipts** `Data/PackManifests/<id>.json` with per-layer counts, removed duplicates, reversed rings, grouped identities, exclusions, evidence and overflow lists, property coverage and section hashes. Summary: [SC04-packs.md](SC04-packs.md).
- **Fixture pack** (465 KB, committed) for unit tests: the five SC01 countries and their places, a grouped river, the null shape, Fort Peck Lake and a few features per remaining layer.

## Gate evidence

| Gate | Evidence |
| --- | --- |
| Two clean canonical builds | `build_pack.py --check`: second build in a separate process with another hash seed; Standard, Detail and fixture are byte-identical and match the receipts. |
| Inspectable receipts | `Data/PackManifests/*.json` and [SC04-packs.md](SC04-packs.md). |
| Import-to-pack fidelity | Builder round-trip (every feature, exact bits); Swift test compares each admin0 ring of the fixture pack with the SC01 GeoJSON fixtures, which a separate tool extracts: every ring is the reversed source ring, bit for bit. |
| Stable IDs | `<namespace>:<NE_ID>`, unique per layer (verified for all 22,969 features of both packs); geometry-only layers use `<namespace>/<detail>/<record>`, explicitly not stable across details. |
| Valid names and aliases | All 76,232 (Standard) and 317,661 (Detail) name entries resolve to the property they index; NFC lookup tested with a decomposed query. |
| Size, load, peak memory | Below. |

## Measurements

Host: this cloud container, x86_64, 4 cores, Linux, Swift 6.4.2 release build, three runs each (median shown). Peak RSS is for the whole verify process, which holds every feature of one layer at a time; the process baseline before reading is 15.6 MiB.

| Pack | File | gzip -9 | xz -9 | Read | Open + SHA-256 | Open, no hash | Decode + validate all | Peak RSS |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Standard 50m | 7.50 MiB | 2.97 MiB | 1.50 MiB | 8 ms | 37 ms | 1.2 ms | 34 ms | 40.3 MiB |
| Detail 10m | 41.34 MiB | 18.29 MiB | 8.43 MiB | 44 ms | 201 ms | 2.3 ms | 172 ms | 122.2 MiB |

Against the engineering hypotheses in [natural-earth.md](../docs/natural-earth.md): Standard is within ≤ 10 MiB compressed and ≤ 25 MiB installed. Detail is within ≤ 30 MiB compressed (18.3 MiB gzip) and has no installed budget yet; 41.3 MiB uncompressed is the number to decide on. Of the Standard pack, 2.4 MiB is strings and the name index; of Detail, 9.0 MiB.

## Decisions taken here

- dBASE numeric overflow (values stored as asterisks because the column is too narrow) was not caught by SC03. `check_field_maps.py` now reports it as a finding for runtime fields and requires `"overflow": "absent"`. Affected: `GEONAMESID` (3 records at 50m, 29 at 10m) and `LABELRANK` (Guntur, 10m). Those values are absent at runtime and listed in the receipts.
- Grouped lakes: besides the decided name alias, one lake (`1159123091`, 50m) has a different `min_label` on its secondary piece; the primary value is kept and the other is listed as evidence in the receipt. Grouped rivers: five differing `name_alt` values go to evidence, as decided.
- The SC01 GeoJSON fixtures carried NUL padding in `NAME`; the extractor now strips it (geometry unchanged).

## Open (HOLD)

- Coordinate codec: plain f64 is the lossless baseline. A lossless delta or shared-arc codec needs measurements against these numbers (SC06/SC07).
- Detail installed budget is a product decision.
- Self-intersection and hole containment are still not checked (SC01 HOLD).
- Resource targets and consumer isolation builds are SC07; the packs are not committed yet (only receipts and the fixture).
