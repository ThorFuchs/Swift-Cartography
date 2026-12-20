# SC02 — Native projection kernel

Date: 2026-12-20. Status: **implemented; first three profiles qualified against analytic fixtures and a pinned D3-Geo differential.** No map composition, labels or SVG documents yet (SC05).

## Delivered (`CartographyProjection`)

| Part | Content |
| --- | --- |
| Stream | `GeoStreamSink` (radians in spherical stages, output units in planar stages), `PassThroughStage`. |
| Rotation | `SphereRotation` (λ, φ, γ), forward and inverse. |
| Spherical clipping | Antimeridian cutting and small-circle (horizon) clipping with polygon rejoining along the clip edge; spherical point-in-polygon for the uncut case. |
| Resampling | Adaptive subdivision of great-circle edges in output units (default precision √0.5, bounded depth 16, angular limit 30°). |
| Planar clipping | Viewport rectangle clip that keeps holes and rebuilds the frame edge. |
| Profiles | `Projection(.equirectangular)`, `.equalEarth`, `.orthographic` (horizon at 90° + 10⁻⁶), with inverse; scale, translate, centre, rotation, clip extent, precision. |
| Fitting | `fitted(to:_:)` scales and centres any geometry (or the sphere) into a frame; `nil` for empty or degenerate input. |
| Edge policy | Coordinate-linear edges are densified (default 1° steps, ≈ 0.001° deviation at 45°) before they become great-circle arcs; `.asGreatCircle` is an explicit, named reinterpretation. |
| Output | `PlanarGeometry` (points, lines, polygons with rings), `svgPathData`, `PlanarBoundsSink`. |

## Evidence

- **D3-Geo differential:** 40 cases from `Tools/D3Reference` (d3-geo 3.1.2 pinned in `package-lock.json`): five Natural Earth countries and seven synthetic shapes (seam line, polar cap, box with hole, points, meridian over the pole, the sphere) through all three profiles, plus rotations, centre/scale, clip extents, precision 0.1 and 0, and two fits. Every stream event matches in order; every coordinate within **10⁻⁹ output units** (the test asserts 10⁻⁶). CI regenerates the reference and fails on any difference.
- **Independent fixtures:** known points, inverse round trips (all profiles, rotated), equal area of two equal-area bands under Equal Earth (< 0.2 %), hidden hemisphere and horizon circle (radius = scale within 10⁻³), rotation round trip, Fiji split at the seam and whole when centred on 180°, Antarctica spanning the full width at its southernmost source latitude, densified parallel staying on 60° N within 0.01° while the great-circle reading bulges past 65°, fitting inside the frame and centred, clip extent with a preserved hole, finite and bounded output at poles and seam for every profile and precision.
- Preview: `sc02-projection-preview.png` in the project files (Equal Earth, two orthographic views).

## HOLD (not claimed)

- Polygons cut at the antimeridian in the source data stroke their cut edge (visible in Antarctica and Chukotka on a globe). Stroke ownership belongs to map composition (SC05): coastlines come from the coastline layer, fills from polygons.
- Albers, Lambert conformal conic, Natural Earth 1, Mercator and azimuthal equidistant are SC06.
- Spherical summation uses compensated (Neumaier) addition instead of d3-array's exact adder; no case in the differential depends on the difference.
