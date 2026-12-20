# SC06 part 2 — More projections, equal-area choice and locator insets

Date: 2026-12-20. Raw projections in `CartographyProjection/Projection.swift`, declaration and resolver changes in `CartographyMap` (`ProjectionRequest`, `ProjectionGoal.equalArea`, `Decoration.locatorInset`), tests `CartographyProjectionTests` (D3 differential, analytic) and `CartographyMapTests/ProjectionInsetTests.swift`, examples `Examples/MapDeclarations/SC06b/`.

## Projections admitted

| declaration kind | raw projection | d3-geo 3.1.2 equivalent | default scale / clip |
|---|---|---|---|
| `naturalEarth1 {centralMeridian}` | `NaturalEarth1Raw` | `geoNaturalEarth1` | 175.295, antimeridian |
| `albers {standardParallels?, centralMeridian?}` | `ConicEqualAreaRaw` (cylindrical equal-area for parallels symmetric around the Equator) | `geoConicEqualArea().parallels(…)` | 155.424, centre (0°, 33.6442°), antimeridian |
| `azimuthalEqualArea {center}` | `AzimuthalEqualAreaRaw` | `geoAzimuthalEqualArea` | 124.75, circle 170° in maps (d3: 180° − 1e-3), 90° for a hemisphere extent |

- **D3 differential:** 37 new cases (77 in total), all event streams equal within the existing tolerance: the nine reference geometries through each new profile, plus Russia rotated, Albers with custom parallels (Russia, South Africa fitted, a box across the Equator), polar Antarctica and Russia, Fiji at the seam, clip extents and two cases with clip angle 170°.
- **Analytic tests:** equal area of two latitude bands of equal spherical area for Equal Earth, Albers (20°/50° and symmetric −30°/30°) and azimuthal equal-area (rotated); east–west scale is true along both Albers standard parallels (1e-5); the azimuthal outline is a circle of radius 2 × scale; inverse round trips for every profile.
- **Finding: inverted polygon near the antipode.** With d3's clip angle 180° − 1e-3, Antarctica on a north-polar map fills the whole disc (d3 itself gives area 122 869 of a disc of 125 664 for scale 100). At 170° the same polygon is a thin ring at the edge (area 2 151). Maps therefore clip azimuthal equal-area at 170°; the receipt records the angle.

## `automatic` goal `equalArea`

Rule (in order): world → Equal Earth; view beyond ±85° → azimuthal on the pole; centred beyond ±60° → azimuthal on the view; wider than 200° → Equal Earth on the view; centred between 15° and 60°, not crossing the Equator and at least as wide as tall → Albers with one-sixth parallels on the view's meridian; otherwise azimuthal on the view's centre. `reference` and `globe` are unchanged, so every earlier golden file is unchanged.

## Locator inset

`{"kind": "locatorInset", "corner": "topLeft", "diameter": 110, "margin": 10}` draws an orthographic globe centred on the view: halo, water, land (else countries), the view's outline (bounds as declared, or the frame edge inverted onto the sphere) and the globe edge. Rules: window extents only (bounds, fitSubject), diameter ≥ 40, diameter plus margins within half the frame, a view under 4 units on the globe becomes a point. The disc (plus 2 units) is a hard obstacle for every label. The general `InsetSpec` with a child request stays on hold.

## Examples (Standard 50m and Detail 10m, release build, Linux x86_64)

| example | frame | chosen projection | SVG KiB 50m → 10m | time s 50m → 10m |
|---|---|---|---|---|
| world-natural-earth | 960×500 | naturalEarth1 | 1956 → 11776 | 0.73 → 4.39 |
| europe-albers (inset) | 800×600 | albers (38.5°/56.5°, 11.5° E) | 451 → 2228 | 0.28 → 1.19 |
| arctic-polar | 700×700 | azimuthalEqualArea on the North Pole | 850 → 4872 | 0.39 → 2.33 |
| antarctica-polar (inset) | 700×600 | azimuthalEqualArea on the South Pole | 173 → 735 | 0.19 → 0.88 |
| japan-locator (inset) | 600×700 | albers | 130 → 736 | 0.23 → 1.02 |
| south-america-hemisphere | 600×600 | azimuthalEqualArea, clip 90° | 830 → 4977 | 0.27 → 1.64 |
| southern-africa-locator (inset) | 640×520 | azimuthalEqualArea (taller than wide with the Prince Edward Islands) | 71 → 245 | 0.24 → 0.89 |

Golden SVGs from the fixture pack: `southern-africa-locator`, `antarctica-polar` (tolerance 0.011 as before).

## Still open

- General insets (child MapRequest), conformal goal and Lambert conformal conic, azimuthal equidistant, Mercator with a declared latitude limit.
- Self-intersection checks in packs; typed filters, legends, boundary companion layers (unchanged from part 1).
