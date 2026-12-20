# SC01b — Geometry topology (closing the SC01 HOLD)

Date: 2026-12-20. Code: `Sources/CartographyCore/Topology.swift`. Findings:
`Data/TopologyFindings/`.

SC01 left self-intersection, hole containment and hole overlap unchecked. They
are now checked, for both edge models, and nothing is repaired.

## Rules

| Rule | Issue |
| --- | --- |
| A ring is simple: edges meet only at their shared positions; touching itself, crossing itself or doubling back along an edge is invalid | `selfIntersection` |
| Rings of one polygon meet at most at isolated points | `ringsCross` |
| Every hole lies inside its shell | `holeOutsideShell` |
| No hole lies inside another hole | `holesNested` |
| Polygons of one place meet at most at isolated points and do not lie inside one another (an island in a lake's hole is fine) | `polygonsOverlap` |

Coordinate-linear geometry is checked in the longitude/latitude plane, the
space its edges live in; great-circle geometry on the sphere (arc
intersection from the two great-circle normals, containment with d3-geo's
spherical point-in-polygon). The same rings can be valid in one model and not
in the other; a test shows a hole that is inside its shell in the plane and
outside it on the sphere, because the shell's 100°-wide edge along 50° bows
north to about 61.6°.

Edges are found with a sweep over each edge's longitude range (latitude range
on the sphere), so the work stays close to linear for map data: a 200,000
position ring is checked in under half a second in a debug test build.

## Where it applies

| Input | Policy |
| --- | --- |
| `GeoJSONDecoder` | `topology: .reject` (default) fails at the first defect with the ring's JSON Pointer; `.report` accepts and lists every defect as a diagnostic; `.unchecked` skips the sweep |
| Map author inputs and native subject geometry (`MapResolver`) | rejected with the input id and feature id; a defective area would fill unpredictably |
| Natural Earth packs | admitted source data: audited by `cartography-pack verify`, defects recorded per pack, any new or vanished defect fails CI (`--topology`) |
| Core types | `GeoPolygon`, `Place` and `GeoGeometry` gain `topologyIssues(limit:)` and `validateTopology()`; construction is unchanged |

The GeoJSON default and the map resolver now reject input they used to
accept, so the next release is a minor one (0.3.0, docs/support.md).

## Natural Earth findings

| Pack | Layer | Areal features | Defective | Issues | Audit time (release build) |
| --- | --- | --- | --- | --- | --- |
| Standard 50m | admin0-countries | 242 | 0 | — | 0.08 s for the pack |
| | lakes | 406 | 6 | 6 × `polygonsOverlap`: each feature holds the same polygon twice | |
| | land | 1,420 | 0 | — | |
| Detail 10m | admin0-countries | 258 | 1 | `selfIntersection` near 35.62° E, 23.14° N (`natural-earth/admin0:1159320575`) | 3.9 s for the pack |
| | lakes | 1,355 | 3 | 2 × `selfIntersection`, 1 × `polygonsOverlap` | |
| | land | 11 | 0 | — | |

The defects stay in the packs: the pack ids name immutable data, and SC03
forbids silent repair. Each is drawn as the source has it.
small and none was visible in the SC06 comparison maps. A repair, if wanted, belongs in the field maps with a recorded
disposition and a new pack id.

## Reproduce

```sh
swift test --filter "TopologyTests|GeoJSONTopologyTests"
swift build -c release --product cartography-pack
.build/release/cartography-pack verify Sources/CartographyDetail/Resources/natural-earth-v5.1.2-detail-10m.scpack \
  --topology Data/TopologyFindings/natural-earth-v5.1.2-detail-10m.json
```
