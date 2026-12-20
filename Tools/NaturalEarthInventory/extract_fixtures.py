#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Extract small GeoJSON test fixtures from the pinned Natural Earth 50m countries.

Reads the artifacts verified by inventory.py (same cache, same lock) and writes
the selected countries unchanged: shapefile winding (shells clockwise), no
repair, shortest round-trip numbers. A manifest records the source hash.

Usage: python3 Tools/NaturalEarthInventory/extract_fixtures.py [--cache DIR]
"""
import argparse, hashlib, json, os, struct, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import inventory  # noqa: E402

SELECTION = ["FJI", "ATA", "ZAF", "LSO", "RUS"]
LAYER = "50m_cultural/ne_50m_admin_0_countries"
OUT = inventory.ROOT / "Tests/CartographyIOTests/Fixtures"


def records(shp: bytes):
    pos = 100
    while pos < len(shp):
        _, length = struct.unpack(">ii", shp[pos:pos + 8])
        content = shp[pos + 8:pos + 8 + 2 * length]
        pos += 8 + 2 * length
        nparts, npoints = struct.unpack("<ii", content[36:44])
        parts = list(struct.unpack(f"<{nparts}i", content[44:44 + 4 * nparts])) + [npoints]
        base = 44 + 4 * nparts
        pts = struct.unpack(f"<{2 * npoints}d", content[base:base + 16 * npoints])
        yield [[[pts[2 * k], pts[2 * k + 1]] for k in range(parts[p], parts[p + 1])] for p in range(nparts)]


def polygons(rings):
    out = []
    for ring in rings:
        if inventory.shoelace([p[0] for p in ring], [p[1] for p in ring]) < 0 or not out:
            out.append([ring])          # clockwise: a new shell
        else:
            out[-1].append(ring)        # counter-clockwise: hole of the previous shell
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", type=Path, default=Path(os.environ.get("TMPDIR", "/tmp")) / "natural-earth-cache")
    args = parser.parse_args()
    roster = json.loads(inventory.ROSTER.read_text())
    blobs = {}
    for ext in ("shp", "dbf"):
        path = f"{LAYER}.{ext}"
        blobs[ext] = inventory.fetch(inventory.RAW.format(commit=roster["commit"], path=path),
                                     args.cache / roster["commit"] / path)
    header_len, record_len = struct.unpack("<HH", blobs["dbf"][8:12])
    fields, offset = [], 32
    while blobs["dbf"][offset] != 0x0D:
        raw = blobs["dbf"][offset:offset + 32]
        fields.append((raw[:11].split(b"\0", 1)[0].decode(), raw[16]))
        offset += 32
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = {"source": f"{LAYER}.shp", "release": roster["release"], "commit": roster["commit"],
                "sha256": {ext: hashlib.sha256(b).hexdigest() for ext, b in blobs.items()},
                "license": roster["license"], "note": "Unmodified geometry in shapefile winding.", "fixtures": {}}
    for index, rings in enumerate(records(blobs["shp"])):
        start = header_len + index * record_len + 1
        values, pos = {}, start
        for name, length in fields:
            values[name] = blobs["dbf"][pos:pos + length].decode("utf-8").rstrip("\0").strip()
            pos += length
        if values["ADM0_A3"] not in SELECTION:
            continue
        polys = polygons(rings)
        feature = {"type": "Feature", "id": values["NE_ID"],
                   "geometry": {"type": "MultiPolygon", "coordinates": polys},
                   "properties": {"ADM0_A3": values["ADM0_A3"], "NAME": values["NAME"], "NE_ID": values["NE_ID"]}}
        text = json.dumps(feature, separators=(",", ":"), ensure_ascii=False) + "\n"
        name = f"ne_50m_admin_0_{values['ADM0_A3'].lower()}.geojson"
        (OUT / name).write_text(text)
        manifest["fixtures"][name] = {"sha256": hashlib.sha256(text.encode()).hexdigest(),
                                      "polygons": len(polys), "rings": len(rings),
                                      "holes": len(rings) - len(polys),
                                      "vertices": sum(len(r) for r in rings)}
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps(manifest["fixtures"], indent=1))


if __name__ == "__main__":
    main()
