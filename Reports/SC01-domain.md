# SC01 — Geographic domain and GeoJSON adapter

Date: 2026-12-19. Status: **implemented and tested on Linux (Swift 6.4.2)**; Apple platforms run in CI. No projection, catalogue or rendering yet (SC02, SC04, SC05).

## Delivered

| Module | Content |
| --- | --- |
| `CartographyCore` | `Longitude`, `Latitude`, `GeoCoordinate` (finite, WGS 84 degrees, lon/lat order, ±180 both kept, explicit wrapping only); `EdgeInterpolation` (coordinate-linear, great-circle); `GeoPoint`, `GeoPath`, `GeoRing`, `GeoPolygon`, `Place` (empty, Earth, polygons), `GeoGeometry`; `GeoBounds` with planar and spherical bounds (antimeridian, poles, great-circle bulge); `GeoError`, `GeometryLimits`. Pure Swift, no dependencies. |
| `CartographyIO` | Strict RFC 8259 JSON reader (duplicate keys, lone surrogates, leading zeros rejected; number lexemes kept) and deterministic writer; RFC 7946 `GeoJSONDecoder`/`GeoJSONEncoder` with JSON-Pointer errors and diagnostics. |
| `Cartography` | Umbrella re-exporting both, above Swift-DiagramKit. Product `CartographyCore` is the data-free, DiagramKit-free domain. |

## Contracts fixed by tests

- Out-of-range or non-finite coordinates are errors, never clamped or wrapped.
- Rings are closed explicitly; open rings, rings with fewer than four positions, zero-area rings and consecutive duplicates are rejected, not repaired.
- The edge model decides identity: in the lon/lat plane (180, φ) and (-180, φ) or two pole positions are different vertices joined by a real edge (Natural Earth Antarctica); on the sphere they are one point. Antipodal great-circle edges are ambiguous and rejected.
- Interior lies to the left of every ring. Coordinate-linear polygons must be RFC 7946 wound; `GeoPolygon.orienting` and the decoder's default policy reorient by role (shell first) and report every reversed ring. Great-circle input must state its interior side (`interiorLeft`, or `interiorRight` for D3 winding).
- `Place` is not `Equatable`; `isStructurallyIdentical` compares representations only.
- Spherical bounds follow each part's edge model: Fiji and Russia (Natural Earth 50m) cross the antimeridian, caps around a pole cover all longitudes, the complement of a small ring covers the globe.
- GeoJSON: altitude dropped with a diagnostic (or rejected), legacy `crs` other than CRS84 rejected, `bbox` validated (may cross the antimeridian), null geometry ≠ empty geometry, coordinate-linear edges over 180° of longitude flagged, never reinterpreted. Great-circle geometry and the whole Earth are refused by the encoder.

## Evidence

- `swift test`: 66 tests pass (6 suites plus 2 free tests) on Linux x86_64, Swift 6.4.2.
- Fixtures: five unmodified Natural Earth 50m countries (Fiji, Antarctica, South Africa, Lesotho, Russia) extracted by `Tools/NaturalEarthInventory/extract_fixtures.py` from the SC03 lock; manifest with source hashes in `Tests/CartographyIOTests/Fixtures/manifest.json`. CI regenerates them and fails on any difference.

## HOLD (not claimed)

- Ring self-intersection, hole containment and hole overlap are not checked.
- No metric operations (distance, area on the ellipsoid, buffers), no predicates, no region algebra.
- Point-to-place promotion (disk/corridor constructors) is not implemented.
