# SC05b — Labels

Date: 2026-12-20. Module `CartographyMap` (label pass), metrics tool `Tools/LabelMetrics`, tests `CartographyMapTests/LabelTests.swift`.

## What exists

- **Declarations.** `LabelPolicy` (mode, BCP 47 `locale`, ordered `fallbackLocales`, `density` low/normal/high, `padding`, author `overrides` by feature reference) and `LayerLabelPolicy` per layer (`inherit`/`on`/`off`, ordered `fields`: `name`, `elevation`). Strict wire form and canonical JSON. Global `off` wins over any layer. Author points carry an optional `label` in the inputs file.
- **Names.** Override, then each requested tag (exact, Chinese script by tag or region: TW/HK/MO → Hant, else Hans; then the language), then the provider's original label. Every placed label records its name key; fallbacks are counted. The locale selects names only: geometry, projection and worldview are identical for every locale (tested for de, ar, zh-Hans, he, ru).
- **Label classes.** Countries (provider anchor `LABEL_X/Y`, never an invented centroid; must lie inside the projected area and the text must fit it unless the feature is the highlighted subject), subject areas, populated places (capitals first), elevation points (`name` + `elevation` → "Mount Everest 8848 m"), airports/ports on request, author points.
- **Placement.** One global, deterministic greedy pass: role tier, then source importance (LABELRANK, SCALERANK, capital flag, population, elevation), ties by feature id. Area labels are centred; point labels try E, W, NE, SE, NW, SW, N, S. A position must stay inside the frame and clear of placed labels (plus padding); point labels also clear every other point marker. Rank limits rise with density and with the view's zoom (log2 of the scale against a full-width world).
- **Receipt.** Per layer: candidates, placed, suppressions by reason (`rankFiltered`, `noName`, `noAnchor`, `outsideView`, `anchorOutsideArea`, `doesNotFit`, `collision`), name keys, fallbacks and labels with estimated widths; every suppressed label except rank-filtered ones is listed with its reason. `cartography-map render --receipt` prints it.
- **SVG.** `<text>` with halo (`paint-order="stroke"`), `xml:lang` from the name key and `direction="rtl"` for Arabic and Hebrew; the family is the one whose advances placed the text, then Noto Sans and `sans-serif`. Shaping and bidi stay with the renderer.

## Metrics

Advance widths come from Fira Sans Regular and SemiBold, pinned by SHA-256 to `ThorFuchs/Swift-Fonts@3c2d246` (`Data/SourceLocks/label-fonts.json`). The generated table covers Latin, Greek and Cyrillic; CI regenerates it from the pinned faces (`label_metrics.py --check`). Against HarfBuzz shaping of 10,041 Natural Earth names the advance sum differs by 0.64 % (median), 2.15 % (p95). Arabic, Hebrew, Devanagari and Bengali use the 95th percentile of the shaped advance per character from pinned Noto fonts, so at most 5 % of names are wider than their box; CJK, kana and hangul are full width. Details: [SC05b-label-metrics.md](SC05b-label-metrics.md).

## Evidence

| Example (`Examples/MapDeclarations/SC05b`) | Shows |
|---|---|
| `southern-africa-de.json` | German names, capitals first, Lesotho inside South Africa |
| `russia-ar.json` | Arabic names right to left with fallback `en` |
| `world-peaks.json` | elevation field, `noName` for unnamed peaks |
| `labelled-route.json` + inputs | author labels on author points |
| `world-political-de.json` | density `low` on the Standard pack (no golden; fixture pack has five countries) |

- Golden SVGs for the first four from the fixture pack; all seven goldens (SC05 and SC05b) compare with 0.011 numeric tolerance.
- Tests: no two placed labels overlap and no point label covers another marker (de, ar, zh-Hans); placement and SVG are byte-identical across runs; every candidate is accounted for; density changes coverage, not geometry; unadmitted requests (labels on rivers, elevation on countries, `nameForm`, malformed tags, unknown override reference) are typed errors.
- Full `swift test` on Linux (Swift 6.4.2): 127 tests green, 13 new in SC05b.
- Standard pack, CLI release build: world with 1,251 places in German 0.78 s; Europe window (`regional-europe.json` with labels): of 156 visible places 8 are rank-filtered, 130 placed in German (18 collisions) and 129 in Arabic (19).

## HOLD

- Line labels (rivers along their path), water-body and marine labels, curved text.
- `nameForm` short/formal, abbreviation when a country name does not fit.
- Exact shaping-based metrics on Apple (CoreText) and per-glyph kerning; the advance model and the script estimates are recorded instead.
- Preset label defaults (presets keep labels off at version 1; a later preset version can turn them on).
- Worldview-dependent names; Locale never selects a point of view.
