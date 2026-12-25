# Third-party notices

## d3-geo

`Sources/CartographyProjection` reimplements in Swift the stream pipeline and
algorithms of [d3-geo](https://github.com/d3/d3-geo) 3.1.2: rotation,
antimeridian cutting, small-circle and rectangle clipping, polygon rejoining
and containment, adaptive resampling, fitting, and the equirectangular, Equal
Earth and orthographic formulas. `Sources/CartographyCore/Topology.swift` uses d3-geo's spherical
point-in-polygon test (polygonContains) for great-circle hole containment.
No JavaScript is shipped or executed at run
time; `Tools/D3Reference` uses the npm package only to generate test
fixtures.

```
Copyright 2010-2026 Mike Bostock

Permission to use, copy, modify, and/or distribute this software for any purpose
with or without fee is hereby granted, provided that the above copyright notice
and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND
FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS
OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
THIS SOFTWARE.
```

## Natural Earth

Natural Earth vector data v5.1.2 is in the public domain. Made with Natural
Earth (<https://www.naturalearthdata.com>). It is used in three places, all
pinned by SHA-256 in `Data/SourceLocks/natural-earth.json`:

- the packs embedded by `CartographyStandard` (1:50m) and `CartographyDetail`
  (1:10m) and attached to every GitHub release, converted by
  `Tools/NaturalEarthPack` without editing names or geometry (dispositions in
  `Data/FieldMaps`, receipts in `Data/PackManifests`);
- the fixture pack and GeoJSON extracts under `Tests/*/Fixtures`;
- the attribution `Made with Natural Earth.` that every SVG carries in `<desc>`.

The boundaries and names are Natural Earth's default worldview. They are not a
statement by this project about any territory.

## Fira Sans

Used for label metrics only.

`Sources/CartographyMap/LabelFontTables.swift` holds advance widths, ascent
and descent read from Fira Sans Regular and SemiBold (pinned in
`Data/SourceLocks/label-fonts.json`, from Swift-Fonts). No font file or glyph
outline is shipped; SVG and PDF output name the family and the renderer
supplies it. Fira Sans: Copyright (c) 2012-2015, The Mozilla Foundation and
Telefonica S.A., licensed under the SIL Open Font License, Version 1.1.

## Inter

Used for label metrics only.

The same file holds the widths of Inter Regular and SemiBold for the refined
finish, from the variable font pinned in the same lock. No font file or glyph
outline is shipped. Inter: Copyright 2016 The Inter Project Authors
(https://github.com/rsms/inter), licensed under the SIL Open Font License,
Version 1.1.

## Swift packages

Only `MapDiagrams` has a package dependency (Swift-DiagramKit, Apache-2.0).
Through it an app also links Swift-DesignTokens, Swift-Typography, Swift-Color
and Swift-Fonts (all Apache-2.0); Swift-Fonts bundles font files under their
own licences (SIL OFL 1.1 and others, with the licence texts beside them). The
pinned versions, licences and bundled resources are listed in
`Data/ReleaseAdmission/dependencies.json` and checked in CI. Every other
product has no dependency outside this package.

## Build and test tools (not shipped)

`Tools/D3Reference` uses d3-geo from npm, `Tools/LabelMetrics` uses fontTools
(MIT) and, for calibration, HarfBuzz and Noto fonts. They generate committed
tables and fixtures only.
