# SC08 — Release admission

Date: 2026-12-20. Baseline: release 0.2.0 (main `eb84090`). Policy:
[docs/support.md](../docs/support.md).

## Result

| Gate item (qualification.md §2) | Evidence | State |
| --- | --- | --- |
| Public API audit | `API/<module>.api`, 888 public declarations in 9 library modules, generated from the Swift symbol graph by `Tools/APIAudit/api_audit.py`; CI fails on any difference or on an undocumented type, initializer or method | PASS |
| Examples | `Examples/MapDeclarations` (goldens in tests), `Examples/MapDiagrams` (6 valid, 1 invalid, all run in `MapDiagramsTests`), `Examples/Consumers` (3 packages built in CI) | PASS |
| Compatibility | stable surfaces and version rules in docs/support.md; `engineVersion` tied to `VERSION` by the release gate | PASS |
| License and data receipts | THIRD_PARTY_NOTICES.md now covers the shipped packs (Natural Earth, public domain), the Fira Sans metric table (OFL 1.1, no font shipped), the transitive packages and the build-only tools; source locks, pack receipts and `Data/ReleaseAdmission/dependencies.json` are checked | PASS |
| Platform support | macOS 15, iOS 18, Linux with Swift 6.4; PDF only on Apple; other platforms not declared | PASS |
| All declared builds and tests | CI jobs linux, apple (with iOS Simulator build), consumers, packs, d3-reference, source-inventory, release-admission | PASS (CI) |
| Reproducible exports, offline installation | packs build twice byte for byte (`build_pack.py --check`), release assets are the committed resources checked against their receipts, no fetch at build or run time (SC07 consumer check) | PASS |
| Dependency audit | one direct dependency (Swift-DiagramKit, `MapDiagrams` only), four transitive, all Apache-2.0; 3.0 MiB of transitive resources, mostly fonts | PASS |
| Release candidate gate | `check_release.py` runs in CI and before every tag in release.yml | PASS |

## Findings fixed in this wave

1. **Undocumented public entry points.** 120 public types, initializers and
   methods had no documentation comment (for example `MapResolver.resolve`,
   `SVGRenderer.render`, `Presets.expand`, the `GeoStreamSink` requirements).
   All now have one; members that implement a documented protocol requirement
   inherit it, as DocC shows them. 419 properties and enum cases remain
   without a comment; they are counted in each listing's header so the number
   cannot grow unnoticed.
2. **Umbrella linked DiagramKit for nothing.** The `Cartography` product
   imported Swift-DiagramKit without using it, pulling five packages and their
   fonts into apps that only wanted geography. The dependency is removed; only
   `MapDiagrams` carries it.
3. **Open-ended pre-1.0 dependency.** `from: "0.2.0"` admitted every future
   DiagramKit 0.x, including breaking minors, and a lower bound the engine no
   longer builds against. Now `.upToNextMinor(from: "0.3.1")`, matching
   Swift-Diagram-Engine.
4. **Notices covered fixtures only.** The packs shipped since SC07 and the
   label metric table were not in THIRD_PARTY_NOTICES.md. Added, with the
   default-worldview statement.
5. **Engine version could drift.** `engineVersion` was a literal that a
   release could forget; the release workflow now refuses to tag when it
   differs from `VERSION`.

## Measurements

| | |
| --- | --- |
| Public declarations | 888 (Core 134, IO 87, Projection 124, NaturalEarth 124, Map 383, MapDiagrams 20, Standard 7, Detail 7, umbrella 2) |
| Undocumented gated declarations | 120 before, 0 after |
| Transitive resources through `MapDiagrams` | Swift-Fonts 2,925,828 B, Swift-Color 204,020 B, Swift-DesignTokens 12,113 B |
| Local check | `swift test` on Linux (Swift 6.4.2): all suites pass |

## Limitations and HOLD

- The API listing is produced on Linux; the Apple-only PDF renderer in
  `MapDiagrams` is not listed (it adds no public declaration today).
- Breaking-change detection is a reviewed diff, not
  `swift package diagnose-api-breaking-changes`; that tool needs a baseline
  tag built on the same host and can join the gate once 1.0 is near.
- Geometry HOLD items from earlier waves stay open (self-intersection and
  hole containment not validated; filters, legend, hemisphere maps and
  boundary companion layers not built).

## Reproduce

```sh
python3 Tools/APIAudit/api_audit.py --check        # needs Swift 6.4
python3 Tools/ReleaseAdmission/check_release.py
```
