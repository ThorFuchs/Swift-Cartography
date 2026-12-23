# Data maps

Status: implemented 2026-12-23. This lifts the earlier limit SC-D13: Swift-Cartography now draws observations itself instead of leaving every analytical map to a consuming engine. Cartography still looks nothing up. The author states every number, and nothing is estimated or filled in.

A map declaration takes one `data` member (`MapRequest.data`, type `DataLayer`). It holds one table of observations and how it is drawn over the reference layers.

```json
{
  "schemaVersion": 1,
  "data": {
    "type": "choropleth",
    "regions": "iso3166-1:alpha3",
    "rows": [{"region": "DEU", "value": 24.5}, {"region": "POL", "value": 17}, {"region": "SRB"}],
    "scale": {"kind": "classes", "breaks": [10, 20, 30]},
    "legend": {"title": "Rate", "unit": "%"}
  }
}
```

Without a preset, data gets a reference map around it: subject `world`, extent `fitData`, projection `automatic` with goal `equalArea`, the layers `land`, `coastlines` and `boundaries`, water and labels. Every one of these can be declared instead. A preset keeps its own defaults.

## Types

Lengths are in frame units. Members in brackets are optional.

| `type` | Row members | Other members | Drawn as |
| --- | --- | --- | --- |
| `choropleth` | `region`, [`value`], [`geometry`] | [`regions`], [`scale`] | Regions coloured by a value |
| `bivariateChoropleth` | `region`, `a`, `b`, [`geometry`] | `names: {a, b}`, [`regions`], [`classes` 2 or 3, default 3], [`colors`] | Regions coloured by two classes, counted from 0 |
| `densityContours` | `lon`, `lat` | [`bandwidth`, 20], [`levels`, 6] | Filled contours of a Gaussian density, as shares of its peak in the view |
| `hexbin` | `lon`, `lat` | [`radius`, 12], [`scale`] | Points counted in hexagons |
| `boundingBoxes` | `place`, `west`, `south`, `east`, `north`, [`longitudeMode`] | [`color`] | Outlined, named extents |
| `gridContours` | none | `bounds`, `columns`, `rows`, `values`, [`scale`] | Filled contours, linear between the samples |
| `gridRaster` | none | `bounds`, `columns`, `rows`, `values`, [`scale`] | One coloured cell per sample |
| `voronoi` | `site`, `lon`, `lat` | [`color`] | The part of the map nearest to each site |
| `valuedRoute` | `route`, `order`, `lon`, `lat`, `value` | [`scale`] | Great-circle segments, each coloured by the value at its start |
| `vectorArrows` | `lon`, `lat`, `direction`, `magnitude` | [`maximumLength`, 30], [`color`] | Arrows whose length is proportional to the magnitude |
| `spikes` | `lon`, `lat`, `value`, [`label`] | [`maximumHeight`, 60], [`color`] | Spikes whose height is proportional to the value |
| `proportionalSymbols` | `lon`, `lat`, `value`, [`label`] | [`maximumRadius`, 22], [`color`] | Circles whose area is proportional to the value |
| `distanceRings` | `site`, `lon`, `lat` | `center: {site, lon, lat}`, [`rings`] in km, [`color`] | Rings of true distance around the centre, each site with its distance |

All types also take `above` and `legend`. `Examples/MapDiagrams/data-*.map.json` has one document per type; their values are invented for the example.

## Rules

- **Regions.** `regions` names the code list of the catalog (`iso3166-1:alpha2`, `iso3166-1:alpha3`, `naturalEarth:adm0A3`, `featureID`). Without it every row brings a GeoJSON Polygon or MultiPolygon as `geometry`. An unknown code, or two rows for one region, is an error. Natural Earth has no ISO code for a few countries, Norway among them; `naturalEarth:adm0A3` covers all of them.
- **Missing is not zero.** A choropleth row without `value` is drawn in the colour for missing data and named in the legend. Regions without a row stay part of the reference map.
- **Colour scales.** `sequential` and `diverging` take an optional `domain`; a value outside a declared domain is an error. Without one the domain is the data's range widened to round numbers, symmetric around the `midpoint` for `diverging`. `classes` takes rising `breaks`, and a value on a break belongs to the class above it. `colors` run from low to high, `missing` is the colour for missing data. Colours in between are interpolated in OKLab.
- **Grids.** Values run row by row from the north, each row from west to east. `bounds` are the outer edges of the cells, and samples lie at the cell centres. A grid needs exactly `columns × rows` values, at most 20,000. A grid with `longitudeMode: "allLongitudes"` joins at its seam.
- **Directions** are where a vector points to, in degrees clockwise from true north. For wind reported by its origin, add 180° first.
- **On the map plane.** Density, hexagons and Voronoi cells are computed on the projected map, not on the sphere. Use an equal-area projection for the first two, which is the default. A Voronoi border is halfway between two sites on the page; far from the centre of a wide map that is not halfway on the ground.
- **Distances** are great-circle distances on a sphere of radius 6371.0088 km, up to 0.6 % off the ellipsoid. `distanceRings` always uses `azimuthalEquidistant` around its centre; another explicit projection is an error. Rings reach up to 18,000 km.
- **Order.** Areas lie above the last area layer, so borders stay readable. Symbols, boxes, cells and routes lie above every layer. `above` names another layer to draw above.
- **Legend.** On by default, in the first free corner. `corner`, `title` and `unit` refine it, `{"mode": "hidden"}` removes it. Voronoi cells, boxes and rings are labelled directly and have none.
- **Extent `fitData`** frames the data with a margin of 8 %, at least 2° each way. Data wider than 200° of longitude shows the world.
- **Receipt.** `ResolvedMap.data` counts the rows drawn, clipped by the view and missing. A view without any row adds a diagnostic.

## Limits

- One data layer per map. Twin hemispheres take none.
- At most 20,000 rows, 2,000 Voronoi sites; the `map` engine reads at most 262,144 bytes of source.
- Contours are sampled every few points; a region narrower than that can be missed.
- Not included: cartograms, flow maps with bundled lines, dot density and animated maps.
- Choropleths compare regions of unequal size. Colour rates or shares, not totals; for totals use `proportionalSymbols`. The engine cannot tell the two apart and does not warn.
