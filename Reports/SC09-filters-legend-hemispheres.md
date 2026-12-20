# SC09 — Typed filters, legend and hemisphere maps

Date: 2026-12-20. Code: `Sources/CartographyMap/Filter.swift`,
`Sources/CartographyMap/TwinHemispheres.swift`, legend in
`Sources/CartographyMap/Resolver.swift`. Examples:
`Examples/MapDeclarations/SC09/`. Tests: `FilterTests`, `PowerwaveTests`,
two new golden SVGs.

This wave closes three of the four HOLD items left by SC05: typed layer
filters, the legend and hemisphere maps. The boundary companion layer needs
new pack data and follows separately.

## Typed filters (declarations.md §5.1)

`LayerSpec.filter` takes a bounded, typed predicate over a catalog layer. The
wire reader no longer rejects `"filter"`.

| op | Reads | Notes |
| --- | --- | --- |
| `ids` | feature identity | feature ids on any layer; `admin0` aliases on the countries layer |
| `featureClass` | `featureClass` | values from the role's admitted vocabulary, matched without case, stored in the admitted spelling |
| `capitalStatus` | `featureClass` of populated places | `national` (Admin-0 capital), `nationalAlternate` (Admin-0 capital alt), `regional` (Admin-1 capital, Admin-1 region capital, Admin-0 region capital), `none` |
| `rank` | one audited rank per role | countries `LABELRANK`, populated places `SCALERANK`, rivers, lakes, elevation points, airports and ports `scalerank`; land and coastlines admit none |
| `adminWithin` | `relations.ADM0_A3` of populated places | `relation: direct` only; the reference resolves to a country and its Natural Earth code. A code relation, not a spatial test |
| `intersectsBounds` | geometry | exact: coordinate-linear edges are tested in the longitude/latitude plane (segment–box and point-in-ring), great-circle edges in steps of at most 0.25°; antimeridian bounds are two boxes |
| `and`, `or`, `not` | terms | at most 6 levels and 64 operations |

Evaluation is three-valued. A feature whose field is missing is undecided: it
never passes, `not` keeps it undecided, and the layer receipt counts it in
`filterUnknown`, apart from `filteredOut`. A diagnostic names the layer when
any feature is undecided. A filter on a subject or input layer, an unknown
class, a rank on land or coastlines, or `capitalStatus`/`adminWithin` outside
populated places are declaration errors. `withinSubject` and the
`descendant` relation stay unsupported (no admitted hierarchy).

Natural Earth classes Johannesburg as an Admin-0 capital (it hosts the
Constitutional Court) although its `ADM0CAP` is 0. The filter follows the
feature class, so South Africa has four national capitals in the fixture.

## Legend

`Decoration.legend(corner:title:)` draws a key in a frame corner (default
bottom left). Each layer has `LayerSpec.Legend`: `automatic` (listed under
the role name, `Subject` or the input id), `hidden` or `label(text)`. Only
layers that drew at least one feature are listed. Each swatch is drawn with the
layer's own resolved style: a rectangle for areas, a stroke for lines, a
marker for points. The panel and swatches are scene items
(`decoration:legend`); the texts are placed labels in Fira Sans metrics, so
the SVG and PDF renderers draw the legend without changes. The panel is a
hard obstacle for the label pass. A legend in the same corner as a locator
inset, or one that does not fit within half the frame width and the frame
height, is an error. Legend texts are not localized.

## Hemisphere maps

- `Extent.twinHemispheres(dividingMeridian:)` shows the whole world as two
  hemispheres side by side, split along the dividing meridian (default −20°)
  and its antimeridian: west on the left. Each half of the frame is resolved
  as its own hemisphere map with the same subject, layers, theme and labels,
  then shifted into place. The projection must be `automatic`: goal
  `equalArea` gives Lambert azimuthal equal-area, `reference` and `globe` give
  orthographic. `ResolvedMap.panes` records both projections.
- A feature on both hemispheres is drawn in both and counted once in the layer
  receipt; it is named once, in the west, and the second label is counted as
  `repeated`. With a legend, labels under the panel are dropped and counted as
  collisions. A locator inset is not admitted.
- Preset S19 (Hemisphere) draws land, countries, lakes and coastlines with
  water, graticule and sphere outline. It needs a `hemisphere` or
  `twinHemispheres` extent.

## Presets that use filters

| Preset | Layers | Filter |
| --- | --- | --- |
| S03 World capitals | land (hidden in the legend), countries, capitals | `capitalStatus: national` |
| S04 World cities | land (hidden in the legend), countries, cities | `rank ≤ 2` |
| S08 Country gazetteer | countries, places; fit to the subject, highlighted | `adminWithin` each subject country |

## Highlight order fix

Highlighted features used to move to the very top of the scene, so the
populated places of a country locator were hidden under the highlighted
country. They now move to the top of their own layer: neighbours still never
cover the outline, and layers above stay above. The
`southern-africa-locator` golden changes accordingly (places now drawn after
countries).

## Evidence (Standard pack)

| Example | Layer receipts |
| --- | --- |
| world-capitals (S03) | capitals: 202 selected, 1,049 filtered out, 0 undecided |
| south-africa-gazetteer (S08, ZAF) | places: 13 selected, 1,238 filtered out |
| twin-hemispheres (S19, equal area) | panes rotate 110° and −70°; countries 242 of 242 drawn; capitals 202 |
| africa-hemisphere (S19, orthographic) | countries 193 drawn, 49 behind the horizon |
| world-cities-region (S11) | rivers (`River` and rank ≤ 4): 142 selected, 321 filtered out; cities 58; capitals 202 selected, 84 in view |

All five examples resolve against the fixture pack in tests and keep their
canonical JSON stable. Golden SVGs: `twin-hemispheres`,
`south-africa-gazetteer`.

## API

`LayerFilter`, `LayerSpec.Legend`, `LayerSpec.filter`, `LayerSpec.legend`,
`LayerSpec.legendText`, `Decoration.legend`, `Extent.twinHemispheres`,
`LabelSuppression.repeated`, `LayerReceipt.filteredOut`,
`LayerReceipt.filterUnknown`, `ResolvedMap.panes`. `LayerSpec.init` gains two
trailing defaulted parameters. New enum cases and receipt fields need a minor
release (docs/support.md).

## HOLD

- Boundary companion layer (Natural Earth admin-0 boundary lines) and the
  region filter over `CONTINENT`/`REGION_UN`/`SUBREGION`: they need new pack
  ids and follow as their own change.
- `withinSubject` and admin hierarchies (`relation: descendant`).
- Legend texts in other languages; legend for focus styles.

## Reproduce

```sh
swift test --filter "FilterTests|PowerwaveTests|SVGTests"
swift run cartography-map render Examples/MapDeclarations/SC09/twin-hemispheres.json --pack standard --out twin.svg --receipt
```
