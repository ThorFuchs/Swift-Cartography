# SC06 part 1 — Detail comparison, level of detail, physical and airport specimens

Date: 2026-12-20. `DetailComparison` and `PlanarGeometry.simplified(tolerance:)`, CLI `cartography-map compare`, preset S12, label field `iata`, tests `CartographyMapTests/ExtendedTests.swift`.

## Finding: misassigned hole in the Detail pack (fixed)

The first comparison showed Detail regional maps filled entirely with land. Cause: the SC04 builder gave every counter-clockwise ring to the shell before it. In the 10m land shapefile the Caspian Sea hole of Afro-Eurasia follows a small island near the Sinai coast, so the pack stored the Caspian as a hole of that island. A hole outside its shell made the spherical clip judge the island as containing the clip start point and add the whole visible disk; in flat projections the Caspian was drawn as land.

- The builder now assigns each hole to the smallest shell that contains it (planar test in source longitude/latitude) and counts `holesReassigned` in the receipt: exactly 1 in Detail (land), 0 in Standard and the fixture pack. Standard and fixture packs are byte-identical to before; the Detail pack and its receipt change.
- `cartography-pack verify` now checks that every hole lies inside its own shell: 66 holes in Standard and 251 in Detail, no problems.
- This closes the SC03 HOLD "hole containment not checked". Self-intersection is still not checked.

## V06: Standard 50m vs Detail 10m

Same MapSpec, frame and projection on both packs (`Examples/MapDeclarations/SC06/compare-*.json`: land, lakes, coastlines). Deviation is the distance in output units from every Detail coastline vertex to the nearest Standard coastline segment; "beyond 0.5" is the share of Detail vertices more than half a unit away (visible at print and screen resolution). Visible parts are polygons of at least 0.25 square units. LOD 0.25 is the SVG with Douglas–Peucker at 0.25 output units. Times are one resolve plus SVG run on Linux x86_64 (4 cores), release build.

| request | frame | vertices 50m → 10m | visible parts 50m → 10m | SVG KiB 50m → 10m | SVG KiB at LOD 0.25 | time s 50m → 10m | deviation median / p95 / max | beyond 0.5 |
|---|---|---|---|---|---|---|---|---|
| compare-aegean | 240×160 | 1979 → 15746 | 41 → 104 | 34 → 207 | 29 → 70 | 0.05 → 0.29 | 0.29 / 2.89 / 19.18 | 31.2 % |
| compare-aegean | 800×500 | 2007 → 16015 | 41 → 124 | 36 → 225 | 35 → 136 | 0.05 → 0.29 | 0.91 / 8.87 / 32.57 | 70.4 % |
| compare-aegean | 2400×1500 | 2007 → 16015 | 41 → 127 | 38 → 241 | 38 → 208 | 0.05 → 0.31 | 2.73 / 26.62 / 97.71 | 90.5 % |
| compare-caribbean | 240×160 | 3848 → 31921 | 71 → 100 | 65 → 430 | 41 → 91 | 0.05 → 0.32 | 0.12 / 2.88 / 28.00 | 16.5 % |
| compare-caribbean | 800×500 | 3605 → 29476 | 76 → 224 | 65 → 420 | 57 → 159 | 0.05 → 0.37 | 0.40 / 9.82 / 93.35 | 42.4 % |
| compare-caribbean | 2400×1500 | 3605 → 29476 | 76 → 303 | 69 → 453 | 67 → 275 | 0.08 → 0.48 | 1.19 / 29.46 / 280.05 | 76.6 % |
| compare-chile-fjords | 240×160 | 2027 → 19793 | 23 → 123 | 31 → 272 | 21 → 81 | 0.06 → 0.29 | 0.43 / 2.36 / 69.76 | 45.2 % |
| compare-chile-fjords | 800×500 | 2053 → 19946 | 25 → 133 | 33 → 286 | 30 → 148 | 0.04 → 0.24 | 1.35 / 7.35 / 23.57 | 78.6 % |
| compare-chile-fjords | 2400×1500 | 2053 → 19946 | 25 → 133 | 36 → 313 | 35 → 247 | 0.04 → 0.24 | 4.06 / 22.06 / 70.71 | 92.9 % |
| compare-indonesia | 240×160 | 11771 → 77513 | 175 → 215 | 197 → 1031 | 106 → 183 | 0.07 → 0.57 | 0.08 / 0.94 / 44.24 | 8.9 % |
| compare-indonesia | 800×500 | 11061 → 72478 | 208 → 600 | 194 → 1019 | 148 → 321 | 0.07 → 0.56 | 0.26 / 3.20 / 147.48 | 29.3 % |
| compare-indonesia | 2400×1500 | 11061 → 72478 | 209 → 824 | 206 → 1103 | 200 → 592 | 0.11 → 0.61 | 0.77 / 9.61 / 442.45 | 64.5 % |
| compare-norway-fjords | 240×160 | 2873 → 34449 | 38 → 226 | 45 → 469 | 31 → 143 | 0.07 → 0.48 | 0.41 / 2.83 / 8.18 | 44.5 % |
| compare-norway-fjords | 800×500 | 3323 → 37035 | 45 → 493 | 54 → 525 | 48 → 268 | 0.08 → 0.51 | 1.24 / 8.73 / 25.56 | 75.2 % |
| compare-norway-fjords | 2400×1500 | 3323 → 37035 | 45 → 549 | 58 → 573 | 56 → 447 | 0.08 → 0.52 | 3.73 / 26.20 / 76.68 | 91.5 % |
| compare-world | 240×160 | 161197 → 1178106 | 146 → 143 | 2385 → 15220 | 321 → 660 | 0.80 → 5.60 | 0.01 / 0.10 / 16.07 | 1.2 % |
| compare-world | 800×500 | 161237 → 1178146 | 714 → 884 | 2541 → 16409 | 787 → 1618 | 0.77 → 3.94 | 0.04 / 0.35 / 53.57 | 3.3 % |
| compare-world | 2400×1500 | 161261 → 1178170 | 1702 → 3206 | 2700 → 17510 | 1232 → 2914 | 0.61 → 4.24 | 0.11 / 1.05 / 160.70 | 12.1 % |

### Reading

- **World views:** Detail barely changes the drawn coast (p95 deviation 0.10 at 240×160, 0.35 at 800×500, 1.05 at 2400×1500) at about 7 times the vertices and 6 to 10 times the time. Standard is the right product for world maps, locators and thumbnails.
- **Regional views:** Detail is visibly different from 800×500 upwards: p95 deviation 3 to 10 units, 29 to 79 % of Detail vertices beyond half a unit, and 3 to 11 times as many visible parts (islands, skerries, fjord shores). At 240×160 the difference is borderline, with a p95 of 1 to 3 units.
- **Cost:** Detail SVGs are 5 to 10 times larger without level of detail. At LOD 0.25 they are 2 to 6 times larger. Large maxima in deviation are islands that exist only in Detail.
- **Policy:** the consumer chooses the product. There is no runtime substitution between packs. The evidence supports Standard for world and locator maps and Detail for regional and country maps at document size and above.

## Level of detail

`SVGRenderer(simplification:)` and `cartography-map render --simplify <units>` apply Douglas–Peucker in output units to fills and outlines. Kept vertices are original vertices, and no original vertex lies further than the tolerance from its simplified chain (tested). Rings and lines below the tolerance are dropped. The default is off, so all golden SVGs are unchanged. At 240×160 the remaining world SVG is dominated by per-feature markup (about 1,300 paths with `data-feature`), not by coordinates. A merged-layer output mode is HOLD.

## Specimens

- **S12 Physical reference** (preset, version 1): land, lakes, rivers, coastlines, and peaks labelled with `name` and `elevation`. Defaults are world subject and extent with water and a 30° graticule. Examples: `physical-world.json` and `physical-alps.json`. In the Alps the 50m catalog has one named peak (Mont Blanc); labels are only what the catalog supplies.
- **Airports and ports:** the `iata` label field appends the code (`Flughafen Frankfurt am Main (FRA)`). An airport without a code keeps its name alone, counted as `missingFields` in the receipt, and no code is invented. `iata` on any other layer is an error. Example: `airports-europe.json`. The data are Natural Earth 5.1.2 as pinned, for example Berlin-Tegel (TXL), which closed in 2020. No currency is claimed.

## Evidence

- `swift test` on Linux (Swift 6.4.2): 132 tests green, 5 new.
- `build_pack.py --check` (two clean builds) and `cartography-pack verify` for Standard and Detail pass.

## HOLD

- Additional projections (Natural Earth 1, Albers, polar), insets and globe specimens: next SC06 part.
- Line labels for rivers, marine and physical-region labels.
- Merged-layer SVG output; LOD by feature relevance; 110m reference pack.
- Self-intersection checks in the builder.
