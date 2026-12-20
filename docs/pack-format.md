# Pack format `swift-cartography/pack@1`

Date: 2026-12-20. Status: implemented (SC04). Writer: `Tools/NaturalEarthPack/build_pack.py`. Reader: `Sources/CartographyNaturalEarth` (`NaturalEarthPack`). A second, independent reader in the builder (`decode_pack`) round-trips every pack before it is written.

A pack is one immutable file holding the admitted layers of one detail level. It is lossless with respect to the admitted import: coordinates keep their exact IEEE-754 bits from the source shapefile, properties keep their typed values, and every normalization (ring reversal, duplicate-vertex removal, grouping, exclusions, overflow) is counted in the receipt, not hidden.

## Layout

All integers are little-endian, unsigned unless noted. No alignment or padding. No Swift object layout is persisted.

```
magic        8 bytes   "SCNEPACK"
major        u16       1 (a reader rejects any other major)
minor        u16       0 (additive changes only)
manifestLen  u32
manifest     manifestLen bytes of canonical JSON (UTF-8, sorted keys, no whitespace)
sections     contiguous, in manifest order, no gaps, nothing after the last one
```

The manifest carries format, id, profile, detail, coverage, provider, release, source commit, licence, attribution, worldview statement, builder version, one entry per layer (role, namespace, layer version, geometry kind, edge model, feature and vertex counts, bounds, property schema, source SHA-256 of `.shp` and `.dbf`), the string and name counts, and one entry per section: `name`, `offset` (from the end of the manifest), `length`, `sha256`. The reader verifies every section hash on open unless the caller already verified the whole file against a pinned receipt.

## Sections

**`strings`**: `u32 count`, `u32 offsets[count + 1]` (relative to the first string byte, ascending, first 0, last = byte length), then the UTF-8 bytes. Strings are deduplicated and sorted by their UTF-8 bytes. Every text in the pack (identity keys, property values, part classes, index names and keys) is a `u32` index into this table.

**`layer:<role>`**, one per layer in manifest order: `u32 featureCount`, `u32 featureOffsets[featureCount + 1]` (relative to the section start, ascending; the last equals the section length), then the features. Features are sorted by source ID; geometry-only layers (land, coastline) are sorted by source record. That order is the identity index: lookup is a binary search over the feature headers.

Feature record:

```
kind         u8    1 point, 2 paths, 3 polygons (must equal the layer's geometry)
flags        u8    bit 0: has source ID; other bits must be 0
propCount    u16
sourceID     i64   only when flags bit 0
key          u32   string: "<namespace>:<sourceID>" or "<namespace>/<detail>/<record>"
recordCount  u32   >= 1
records      u32[recordCount]   source record indices merged into this feature, source order
properties   propCount × (u16 keyIndex, value)   keyIndex ascending, into the layer's property schema
                   string: u32 string index · integer: i64 · number: f64
geometry
  point      f64 longitude, f64 latitude
  paths      u32 parts; per part: u32 class (string index, 0xFFFFFFFF none), u32 n, n × (f64 lon, f64 lat)
  polygons   u32 polygons; per polygon: u32 rings (shell first); per ring: u32 n, n × (f64 lon, f64 lat)
```

Rings are stored closed (last position repeats the first) and interior-left (RFC 7946 winding; the builder reverses shapefile rings). Paths and rings carry the layer's edge model (`coordinateLinear` for every Natural Earth layer); point layers declare `none`. An absent property is an absent key: sentinels such as `-99` or `""` never reach the pack.

**`names`**: `u32 count`, then `count` entries of 16 bytes: `u32 name` (string, Unicode NFC), `u16 layer`, `u16 reserved = 0`, `u32 feature`, `u32 key` (string, the property the name came from, e.g. `names.label`, `names.variants.alias`, `names.localized.de`). Entries are sorted by (name UTF-8 bytes, layer, feature, key bytes). The reader normalizes a query to NFC and binary-searches; case- or diacritic-folded search is a reader-side index built on demand, not part of the format.

## Property keys

Keys come from the field-map targets (`Data/FieldMaps/<role>.json`): `{field}` is the source field name, `[x]` becomes `.x`, localized names use BCP 47 tags (`zh` → `zh-Hans`, `zht` → `zh-Hant`). The admin0 label anchor is stored as `labelAnchor.longitude` / `labelAnchor.latitude` and validated as a coordinate. Grouped lakes keep a second spelling as `names.variants.alias`.

## Determinism and verification

`build_pack.py --check` builds every profile twice (the second time in a separate process with another hash seed and an empty output directory), fails unless both are byte-identical, and compares the receipts in `Data/PackManifests/` and the committed fixture pack. `cartography-pack verify <pack> --receipt <json>` decodes and validates every feature with the CartographyCore constructors and checks counts, vertices, identities, the name index, size and SHA-256 against the receipt. CI runs both.

## Versioning

The format version, the builder version and the data snapshot (`id`) are independent. A minor version may add manifest keys or sections that older readers ignore; anything else is a new major. A pack id is never reused for different bytes.
