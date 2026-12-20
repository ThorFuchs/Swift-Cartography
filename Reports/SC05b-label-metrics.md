# SC05b label metrics

Tools: fonttools 4.69.1, uharfbuzz 0.57.0. Corpus: 24551 distinct NFC label names (names.label and names.localized.*) of countries, populated places and elevation points in `natural-earth-v5.1.2-standard-50m.scpack`.

## Measured scripts (Fira Sans Regular advance table)

10041 names are fully covered by the advance table (Latin, Greek, Cyrillic). Model = sum of advances; reference = HarfBuzz shaping of the same font with default features (kerning, ligatures).

| | median | p95 | max | signed mean |
|---|---|---|---|---|
| relative width error | 0.64 % | 2.15 % | 7.04 % | +0.80 % |

The collision padding (2 pt default) absorbs this; the model slightly over-estimates on average because kerning only tightens.

## Estimated scripts (average advance per character)

The model uses the 95th percentile of the shaped advance per character, so boxes err on the wide side.

| script | font | names | mean em/char | model em/char (p95) | median over-estimate | names wider than box |
|---|---|---|---|---|---|---|
| arabic | NotoSansArabic Regular | 4213 | 0.4313 | 0.5472 | +27.3 % | 210 (5.0 %) |
| hebrew | NotoSansHebrew Regular | 1545 | 0.4791 | 0.5753 | +19.6 % | 78 (5.0 %) |
| devanagari | NotoSansDevanagari Regular | 1559 | 0.3789 | 0.5064 | +31.5 % | 77 (4.9 %) |
| bengali | NotoSansBengali Regular | 1555 | 0.4307 | 0.5893 | +34.5 % | 78 (5.0 %) |
| han, kana, hangul | full width by design | — | 1.0 | 1.0 | — | — |
| other | fixed | 5 | — | 0.6 | — | — |

Estimated widths are a placement model, not shaping: the SVG renderer shapes the text (bidi, contextual forms). Pinned fonts and hashes are in `Data/SourceLocks/label-fonts.json`.
