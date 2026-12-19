#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""SC03 read-only Natural Earth source inventory.

Fetches the pinned original shapefile artifacts named in roster.json, hashes
them and inspects them with the standard library only (no GDAL, no repair).
Writes

  Data/SourceLocks/natural-earth.json         source lock (URLs, bytes, SHA-256)
  Data/SourceInventory/<scale>/<layer>.json   per-layer schema and geometry audit
  Data/SourceInventory/crosswalk.json         50m/10m identity audit
  Reports/SC03-natural-earth-inventory.md     human-readable summary

Everything except the retrieval timestamp in the lock is a pure function of
the source bytes. `--check` re-fetches (or reuses --cache) and fails when any
hash or generated file differs from the committed one.

Usage:
  python3 Tools/NaturalEarthInventory/inventory.py [--cache DIR] [--check]
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import math
import os
import struct
import sys
import urllib.request
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ROSTER = Path(__file__).resolve().parent / "roster.json"
RAW = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/{commit}/{path}"
TOOL_VERSION = "1"
LOW_CARDINALITY = 24          # list value counts for fields with at most this many values
SENTINELS = ("-99", "-99.0", "-99.00", "-999", "-9999", "-1")

SHAPE_TYPES = {0: "Null", 1: "Point", 3: "PolyLine", 5: "Polygon", 8: "MultiPoint",
               11: "PointZ", 13: "PolyLineZ", 15: "PolygonZ", 18: "MultiPointZ",
               21: "PointM", 23: "PolyLineM", 25: "PolygonM", 28: "MultiPointM", 31: "MultiPatch"}


# --------------------------------------------------------------------------- fetch

def fetch(url: str, dest: Path) -> bytes:
    if dest.exists():
        return dest.read_bytes()
    dest.parent.mkdir(parents=True, exist_ok=True)
    for attempt in range(4):
        try:
            with urllib.request.urlopen(url, timeout=120) as response:
                data = response.read()
            break
        except OSError:
            if attempt == 3:
                raise
    tmp = dest.with_suffix(dest.suffix + ".part")
    tmp.write_bytes(data)
    tmp.replace(dest)
    return data


# --------------------------------------------------------------------------- dbf

def read_dbf(data: bytes, encoding: str, id_field: str | None) -> dict:
    records, header_len, record_len = struct.unpack("<IHH", data[4:12])
    fields = []
    offset = 32
    while data[offset] != 0x0D:
        raw = data[offset:offset + 32]
        name = raw[:11].split(b"\0", 1)[0].decode("ascii")
        fields.append({"name": name, "type": chr(raw[11]), "length": raw[16], "decimals": raw[17]})
        offset += 32
    stats = [{"empty": 0, "values": Counter(), "min": None, "max": None, "undecodable": 0,
              "nonNumeric": 0, "sentinels": Counter()} for _ in fields]
    deleted = 0
    ids: list[str] = []
    id_index = None
    if id_field is not None:
        lowered = [f["name"].lower() for f in fields]
        id_index = lowered.index(id_field.lower()) if id_field.lower() in lowered else None
    for r in range(records):
        start = header_len + r * record_len
        record = data[start:start + record_len]
        if record[:1] == b"*":
            deleted += 1
        pos = 1
        for i, field in enumerate(fields):
            raw = record[pos:pos + field["length"]]
            pos += field["length"]
            st = stats[i]
            try:
                text = raw.decode(encoding).strip()
            except UnicodeDecodeError:
                st["undecodable"] += 1
                text = raw.decode("latin-1").strip()
            text = text.rstrip("\0").strip()
            if i == id_index:
                ids.append(text)
            if text == "":
                st["empty"] += 1
                continue
            st["values"][text] += 1
            if text in SENTINELS:
                st["sentinels"][text] += 1
            if field["type"] in "NF":
                try:
                    value = float(text)
                except ValueError:
                    st["nonNumeric"] += 1
                    continue
                st["min"] = value if st["min"] is None else min(st["min"], value)
                st["max"] = value if st["max"] is None else max(st["max"], value)
    out_fields = []
    for field, st in zip(fields, stats):
        entry = dict(field)
        entry["empty"] = st["empty"]
        entry["distinct"] = len(st["values"])
        if st["undecodable"]:
            entry["undecodable"] = st["undecodable"]
        if st["nonNumeric"]:
            entry["nonNumeric"] = st["nonNumeric"]
        if st["min"] is not None:
            entry["min"] = num(st["min"])
            entry["max"] = num(st["max"])
        if st["sentinels"]:
            entry["sentinelCounts"] = dict(sorted(st["sentinels"].items()))
        if 0 < len(st["values"]) <= LOW_CARDINALITY and field["type"] in "CL":
            entry["valueCounts"] = dict(sorted(st["values"].items()))
        out_fields.append(entry)
    result = {"records": records, "deletedRecords": deleted, "headerBytes": header_len,
              "recordBytes": record_len, "fields": out_fields}
    if id_index is not None:
        counts = Counter(ids)
        result["identity"] = {
            "field": fields[id_index]["name"],
            "empty": counts.get("", 0),
            "duplicateValues": sorted(k for k, v in counts.items() if v > 1 and k != ""),
        }
    elif id_field is not None:
        result["identity"] = {"field": None, "note": f"declared id field {id_field} absent"}
    return result, ids


def num(value: float):
    return int(value) if value == int(value) and abs(value) < 2 ** 53 else value


# --------------------------------------------------------------------------- shp

def read_shp(data: bytes) -> dict:
    code, = struct.unpack(">i", data[0:4])
    words, = struct.unpack(">i", data[24:28])
    version, shape_type = struct.unpack("<ii", data[28:36])
    xmin, ymin, xmax, ymax = struct.unpack("<4d", data[36:68])
    stats = Counter()
    types = Counter()
    max_part = 0
    max_parts = 0
    pos = 100
    while pos < len(data):
        _, length = struct.unpack(">ii", data[pos:pos + 8])
        content = data[pos + 8:pos + 8 + 2 * length]
        pos += 8 + 2 * length
        stats["records"] += 1
        rtype, = struct.unpack("<i", content[:4])
        types[SHAPE_TYPES.get(rtype, str(rtype))] += 1
        if rtype == 0:
            stats["nullShapes"] += 1
            continue
        if rtype in (1, 11, 21):
            x, y = struct.unpack("<2d", content[4:20])
            check_point(x, y, stats)
            stats["vertices"] += 1
            continue
        if rtype in (8, 18, 28):
            n, = struct.unpack("<i", content[36:40])
            pts = struct.unpack(f"<{2 * n}d", content[40:40 + 16 * n])
            for k in range(n):
                check_point(pts[2 * k], pts[2 * k + 1], stats)
            stats["vertices"] += n
            continue
        nparts, npoints = struct.unpack("<ii", content[36:44])
        parts = list(struct.unpack(f"<{nparts}i", content[44:44 + 4 * nparts])) + [npoints]
        base = 44 + 4 * nparts
        pts = struct.unpack(f"<{2 * npoints}d", content[base:base + 16 * npoints])
        stats["parts"] += nparts
        stats["vertices"] += npoints
        max_parts = max(max_parts, nparts)
        polygon = rtype in (5, 15, 25)
        for p in range(nparts):
            a, b = parts[p], parts[p + 1]
            max_part = max(max_part, b - a)
            xs = pts[2 * a:2 * b:2]
            ys = pts[2 * a + 1:2 * b:2]
            for x, y in zip(xs, ys):
                check_point(x, y, stats)
            for k in range(1, len(xs)):
                if xs[k] == xs[k - 1] and ys[k] == ys[k - 1]:
                    stats["consecutiveDuplicateVertices"] += 1
                if abs(xs[k] - xs[k - 1]) > 180:
                    stats["edgesSpanningOver180Longitude"] += 1
            if any(abs(x) == 180 for x in xs):
                stats["partsTouchingAntimeridian"] += 1
            if any(abs(y) == 90 for y in ys):
                stats["partsTouchingPole"] += 1
            if polygon:
                if len(xs) < 4:
                    stats["ringsWithFewerThan4Positions"] += 1
                if xs[0] != xs[-1] or ys[0] != ys[-1]:
                    stats["unclosedRings"] += 1
                area = shoelace(xs, ys)
                if area < 0:
                    stats["ringsClockwise"] += 1      # shapefile outer ring
                elif area > 0:
                    stats["ringsCounterClockwise"] += 1  # shapefile hole
                else:
                    stats["ringsZeroArea"] += 1
    result = {
        "fileCode": code, "version": version, "declaredBytes": words * 2,
        "shapeType": SHAPE_TYPES.get(shape_type, str(shape_type)),
        "bbox": [num(xmin), num(ymin), num(xmax), num(ymax)],
        "recordTypes": dict(sorted(types.items())),
        "maxVerticesPerPart": max_part, "maxPartsPerRecord": max_parts,
    }
    for key in ("records", "nullShapes", "parts", "vertices", "nonFiniteCoordinates",
                "longitudeOutOfRange", "latitudeOutOfRange", "consecutiveDuplicateVertices",
                "edgesSpanningOver180Longitude", "partsTouchingAntimeridian", "partsTouchingPole",
                "ringsClockwise", "ringsCounterClockwise", "ringsZeroArea", "unclosedRings",
                "ringsWithFewerThan4Positions"):
        result[key] = stats.get(key, 0)
    return result


def check_point(x: float, y: float, stats: Counter) -> None:
    if not (math.isfinite(x) and math.isfinite(y)):
        stats["nonFiniteCoordinates"] += 1
        return
    if abs(x) > 180:
        stats["longitudeOutOfRange"] += 1
    if abs(y) > 90:
        stats["latitudeOutOfRange"] += 1


def shoelace(xs, ys) -> float:
    total = 0.0
    for k in range(len(xs) - 1):
        total += xs[k] * ys[k + 1] - xs[k + 1] * ys[k]
    return total / 2


def shx_records(data: bytes) -> int:
    words, = struct.unpack(">i", data[24:28])
    return (words * 2 - 100) // 8


# --------------------------------------------------------------------------- main

def build(cache: Path) -> tuple[dict, dict[str, str]]:
    roster = json.loads(ROSTER.read_text())
    commit = roster["commit"]
    lock_layers = []
    outputs: dict[str, str] = {}
    ids_by_role: dict[str, dict[str, list[str]]] = {}
    summary = []
    for scale in roster["scales"]:
        for layer in roster["layers"]:
            stem = f"ne_{scale}_{layer['name']}"
            folder = f"{scale}_{layer['theme']}"
            files = {}
            blobs = {}
            for ext in roster["extensions"]:
                path = f"{folder}/{stem}.{ext}"
                url = RAW.format(commit=commit, path=path)
                data = fetch(url, cache / commit / path)
                blobs[ext] = data
                files[ext] = {"path": path, "url": url, "bytes": len(data),
                              "sha256": hashlib.sha256(data).hexdigest()}
            encoding = blobs["cpg"].decode("ascii").strip() or "latin-1"
            py_encoding = {"UTF-8": "utf-8", "UTF8": "utf-8"}.get(encoding.upper(), encoding)
            dbf, ids = read_dbf(blobs["dbf"], py_encoding, layer["id_field"])
            shp = read_shp(blobs["shp"])
            version = blobs["VERSION.txt"].decode("utf-8").strip()
            inventory = {
                "schema": "swift-cartography/natural-earth-inventory@1",
                "tool": f"Tools/NaturalEarthInventory/inventory.py@{TOOL_VERSION}",
                "role": layer["role"], "scale": scale, "layer": stem,
                "release": roster["release"], "commit": commit,
                "layerVersion": version, "encoding": encoding,
                "crs": blobs["prj"].decode("utf-8").strip(),
                "files": {ext: {"bytes": f["bytes"], "sha256": f["sha256"]} for ext, f in files.items()},
                "shx": {"records": shx_records(blobs["shx"])},
                "shp": shp, "dbf": dbf,
                "checks": checks(shp, dbf, shx_records(blobs["shx"])),
            }
            outputs[f"Data/SourceInventory/{scale}/{stem}.json"] = dumps(inventory)
            ids_by_role.setdefault(layer["role"], {})[scale] = ids
            lock_layers.append({"role": layer["role"], "scale": scale, "layer": stem,
                                "layerVersion": version, "files": list(files.values())})
            summary.append(inventory)
    lock = {
        "schema": "swift-cartography/source-lock@1",
        "provider": roster["provider"], "repository": roster["repository"],
        "release": roster["release"], "commit": commit,
        "license": roster["license"], "attribution": roster["attribution"],
        "tool": f"Tools/NaturalEarthInventory/inventory.py@{TOOL_VERSION}",
        "layers": lock_layers,
    }
    crosswalk = crosswalk_audit(roster, ids_by_role)
    outputs["Data/SourceInventory/crosswalk.json"] = dumps(crosswalk)
    outputs["Reports/SC03-natural-earth-inventory.md"] = report(roster, summary, crosswalk)
    return lock, outputs


def checks(shp: dict, dbf: dict, shx: int) -> list[str]:
    """Findings that need an explicit disposition before admission (never repaired here)."""
    found = []
    if shp["records"] != dbf["records"]:
        found.append(f"shp has {shp['records']} records, dbf {dbf['records']}")
    if shx != shp["records"]:
        found.append(f"shx indexes {shx} records, shp has {shp['records']}")
    for key in ("nullShapes", "nonFiniteCoordinates", "longitudeOutOfRange", "latitudeOutOfRange",
                "consecutiveDuplicateVertices", "edgesSpanningOver180Longitude", "unclosedRings",
                "ringsZeroArea", "ringsWithFewerThan4Positions"):
        if shp[key]:
            found.append(f"{key}: {shp[key]}")
    if dbf["deletedRecords"]:
        found.append(f"deletedRecords: {dbf['deletedRecords']}")
    for field in dbf["fields"]:
        if field.get("undecodable"):
            found.append(f"field {field['name']}: {field['undecodable']} values not decodable")
    identity = dbf.get("identity")
    if identity and identity.get("field"):
        if identity["empty"]:
            found.append(f"identity {identity['field']}: {identity['empty']} empty")
        if identity["duplicateValues"]:
            found.append(f"identity {identity['field']}: {len(identity['duplicateValues'])} duplicated values")
    elif identity:
        found.append(identity["note"])
    return found


def crosswalk_audit(roster: dict, ids_by_role: dict) -> dict:
    layers = []
    for layer in roster["layers"]:
        if layer["id_field"] is None:
            layers.append({"role": layer["role"], "status": "no source identifier",
                           "note": "Geometry-only layer; identity is positional and per scale."})
            continue
        a = [i for i in ids_by_role[layer["role"]].get("50m", []) if i]
        b = [i for i in ids_by_role[layer["role"]].get("10m", []) if i]
        sa, sb = set(a), set(b)
        layers.append({"role": layer["role"], "field": layer["id_field"],
                       "records50m": len(a), "records10m": len(b),
                       "shared": len(sa & sb), "only50m": len(sa - sb), "only10m": len(sb - sa),
                       "only50mSample": sorted(sa - sb)[:10]})
    return {"schema": "swift-cartography/natural-earth-crosswalk@1",
            "release": roster["release"], "commit": roster["commit"], "layers": layers}


def report(roster: dict, summary: list[dict], crosswalk: dict) -> str:
    lines = [
        "# SC03 — Natural Earth source inventory",
        "",
        f"Generated by `Tools/NaturalEarthInventory/inventory.py` (tool version {TOOL_VERSION}) from "
        f"Natural Earth {roster['release']}, commit `{roster['commit']}` of "
        f"[nvkelso/natural-earth-vector]({roster['repository']}). Do not edit by hand.",
        "",
        "Status: **inventory only**. Every artifact is pinned by SHA-256 in "
        "[`Data/SourceLocks/natural-earth.json`](../Data/SourceLocks/natural-earth.json); per-layer schemas, "
        "geometry statistics and field coverage are in [`Data/SourceInventory/`](../Data/SourceInventory/). "
        "Nothing was repaired, dropped or converted. Findings below need an explicit disposition "
        "(field maps, SC03 admission) before any pack is compiled (SC04).",
        "",
        "## Layers",
        "",
        "| Scale | Layer | Version | Encoding | Records | Geometry | Parts | Vertices | Fields | Findings |",
        "| --- | --- | --- | --- | ---: | --- | ---: | ---: | ---: | --- |",
    ]
    for inv in summary:
        shp, dbf = inv["shp"], inv["dbf"]
        lines.append(
            f"| {inv['scale']} | `{inv['layer']}` | {inv['layerVersion']} | {inv['encoding']} | "
            f"{dbf['records']} | {shp['shapeType']} | {shp['parts']} | {shp['vertices']} | "
            f"{len(dbf['fields'])} | {len(inv['checks'])} |")
    lines += ["", "## Findings needing a disposition", ""]
    for inv in summary:
        if inv["checks"]:
            lines.append(f"- **{inv['scale']} {inv['role']}**: " + "; ".join(inv["checks"]))
    lines += ["", "## Seams, poles and ring orientation", "",
              "Shapefile outer rings are clockwise and holes counter-clockwise in the longitude/latitude plane; "
              "the importer must convert to the engine's interior-left convention explicitly.", "",
              "| Scale | Layer | Rings CW | Rings CCW | Parts on ±180° | Parts on a pole | Edges over 180° | Bounding box |",
              "| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |"]
    for inv in summary:
        shp = inv["shp"]
        lines.append(
            f"| {inv['scale']} | {inv['role']} | {shp['ringsClockwise']} | {shp['ringsCounterClockwise']} | "
            f"{shp['partsTouchingAntimeridian']} | {shp['partsTouchingPole']} | "
            f"{shp['edgesSpanningOver180Longitude']} | {', '.join(str(v) for v in shp['bbox'])} |")
    lines += ["", "## Cross-scale identity (50m vs 10m)", "",
              "| Layer | Field | 50m | 10m | Shared | Only 50m | Only 10m |",
              "| --- | --- | ---: | ---: | ---: | ---: | ---: |"]
    for entry in crosswalk["layers"]:
        if "field" not in entry:
            lines.append(f"| {entry['role']} | — | | | | | {entry['status']} |")
            continue
        lines.append(f"| {entry['role']} | `{entry['field']}` | {entry['records50m']} | {entry['records10m']} | "
                     f"{entry['shared']} | {entry['only50m']} | {entry['only10m']} |")
    lines += ["", "A shared identifier is a lead for the crosswalk, not proof of the same feature: "
              "the audited crosswalk (SC03 admission) must still confirm kind and geometry.", "",
              "## Coverage of identity and name fields", "",
              "| Scale | Layer | Field | Filled | Distinct |", "| --- | --- | --- | ---: | ---: |"]
    for inv in summary:
        records = inv["dbf"]["records"]
        for field in inv["dbf"]["fields"]:
            name = field["name"].upper()
            if name in ("NE_ID", "WIKIDATAID", "ISO_A2", "ISO_A3", "ADM0_A3", "NAME", "NAME_EN", "NAME_DE",
                        "NAME_ZH", "NAME_ZHT", "NAME_AR", "IATA_CODE", "GPS_CODE", "ELEVATION", "FEATURECLA",
                        "SCALERANK", "LABELRANK"):
                lines.append(f"| {inv['scale']} | {inv['role']} | `{field['name']}` | "
                             f"{records - field['empty']}/{records} | {field['distinct']} |")
    lines += ["", "## Not done in this inventory", "",
              "- No field map, sentinel normalization or ID registry is admitted yet (needs Data/FieldMaps/).",
              "- Ring validity beyond closure, orientation and zero area (self-intersection, hole containment) "
              "is not checked here.",
              "- naturalearthdata.com download archives were not compared, because the host is not reachable from "
              "the build environment; the lock pins the provider's GitHub repository at the release commit.",
              ""]
    return "\n".join(lines)


def dumps(value) -> str:
    return json.dumps(value, indent=2, ensure_ascii=False, sort_keys=False) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cache", type=Path, default=Path(os.environ.get("TMPDIR", "/tmp")) / "natural-earth-cache")
    parser.add_argument("--check", action="store_true", help="verify committed lock and inventory")
    args = parser.parse_args()
    lock, outputs = build(args.cache)
    lock_path = ROOT / "Data/SourceLocks/natural-earth.json"
    if args.check:
        failures = []
        committed = json.loads(lock_path.read_text())
        strip = lambda l: [{k: v for k, v in x.items()} for x in l["layers"]]
        if strip(committed) != strip(lock):
            failures.append("Data/SourceLocks/natural-earth.json: artifacts differ")
        for rel, text in outputs.items():
            path = ROOT / rel
            if not path.exists() or path.read_text() != text:
                failures.append(f"{rel}: differs from a fresh inventory")
        for failure in failures:
            print("FAIL", failure)
        print("OK" if not failures else f"{len(failures)} difference(s)")
        return 1 if failures else 0
    lock["retrievedAt"] = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    lock_path.write_text(dumps(lock))
    for rel, text in outputs.items():
        path = ROOT / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
    print(f"wrote {len(outputs) + 1} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
