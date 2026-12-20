#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""SC04 offline catalog: compile Natural Earth packs from the admitted field maps.

Reads the pinned originals named in Data/SourceLocks/natural-earth.json (each
file is verified against its locked SHA-256 before use), applies
Data/FieldMaps/<role>.json and writes one canonical binary pack per profile:

  standard  1:50m  natural-earth-v5.1.2-standard-50m.scpack
  detail    1:10m  natural-earth-v5.1.2-detail-10m.scpack
  fixture   1:50m  a small subset for unit tests (committed)

plus a receipt per pack (Data/PackManifests/<id>.json) and Reports/SC04-packs.md.
The format is specified in docs/pack-format.md; the Swift decoder lives in
Sources/CartographyNaturalEarth.

The output is a pure function of the locked source bytes and this tool:
records are sorted by identity, strings by UTF-8 bytes, JSON is canonical and
coordinates keep their exact IEEE-754 bits. `--check` builds every profile
twice in separate empty directories, fails unless both builds are byte-identical
and unless the receipts, report and committed fixture pack match.

Usage:
  python3 Tools/NaturalEarthPack/build_pack.py [--cache DIR] [--out DIR] [--check]
      [--profile standard|detail|fixture ...]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import struct
import subprocess
import sys
import tempfile
import unicodedata
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent / "NaturalEarthInventory"))
import inventory  # noqa: E402  (fetch, roster, raw URL)

TOOL_VERSION = "1"
FORMAT = "swift-cartography/pack@1"
MAGIC = b"SCNEPACK"
FORMAT_MAJOR, FORMAT_MINOR = 1, 0
NONE32 = 0xFFFFFFFF

GEOMETRY_KIND = {"none": 0, "point": 1, "paths": 2, "polygons": 3}
VALUE_TYPES = ("string", "integer", "number")

PROFILES = {
    "standard": {"scale": "50m", "file": "natural-earth-v5.1.2-standard-50m.scpack"},
    "detail": {"scale": "10m", "file": "natural-earth-v5.1.2-detail-10m.scpack"},
    "fixture": {"scale": "50m", "file": "natural-earth-v5.1.2-fixture-50m.scpack"},
}
FIXTURE_PACK = ROOT / "Tests/CartographyNaturalEarthTests/Fixtures/natural-earth-v5.1.2-fixture-50m.scpack"

# Fixture selection: the five SC01 countries plus their places, and a handful of
# features that exercise every geometry kind, grouping and exclusion path.
FIXTURE_COUNTRIES = {"FJI", "ATA", "ZAF", "LSO", "RUS"}
FIXTURE_LIMIT = 3

LOCALE_TAGS = {"zh": "zh-Hans", "zht": "zh-Hant"}


class BuildError(Exception):
    pass


# --------------------------------------------------------------------------- source

def load_sources(cache: Path, scale: str) -> dict[str, dict]:
    roster = json.loads(inventory.ROSTER.read_text())
    lock = json.loads((ROOT / "Data/SourceLocks/natural-earth.json").read_text())
    if lock["commit"] != roster["commit"]:
        raise BuildError("source lock and roster name different commits")
    layers = {}
    for entry in lock["layers"]:
        if entry["scale"] != scale:
            continue
        blobs, hashes = {}, {}
        for f in entry["files"]:
            ext = f["path"].split(".", 1)[1]
            data = inventory.fetch(f["url"], cache / lock["commit"] / f["path"])
            digest = hashlib.sha256(data).hexdigest()
            if digest != f["sha256"] or len(data) != f["bytes"]:
                raise BuildError(f"{f['path']}: bytes do not match the source lock")
            blobs[ext] = data
            hashes[ext] = digest
        layers[entry["role"]] = {"entry": entry, "blobs": blobs, "sha256": hashes}
    return layers


def dbf_records(data: bytes, encoding: str) -> tuple[list[str], list[dict[str, str]]]:
    count, header_len, record_len = struct.unpack("<IHH", data[4:12])
    fields, offset = [], 32
    while data[offset] != 0x0D:
        raw = data[offset:offset + 32]
        fields.append((raw[:11].split(b"\0", 1)[0].decode("ascii"), raw[16]))
        offset += 32
    rows = []
    for r in range(count):
        start = header_len + r * record_len
        record = data[start:start + record_len]
        if record[:1] == b"*":
            raise BuildError("deleted dBASE record (not admitted)")
        values, pos = {}, 1
        for name, length in fields:
            values[name] = record[pos:pos + length].decode(encoding).rstrip("\0").strip()
            pos += length
        rows.append(values)
    return [f[0] for f in fields], rows


def shp_records(data: bytes) -> list[dict]:
    """Shapes with their coordinates as exact doubles; parts keep source order."""
    out, pos = [], 100
    while pos < len(data):
        _, length = struct.unpack(">ii", data[pos:pos + 8])
        content = data[pos + 8:pos + 8 + 2 * length]
        pos += 8 + 2 * length
        kind, = struct.unpack("<i", content[:4])
        if kind == 0:
            out.append({"kind": "null"})
        elif kind == 1:
            out.append({"kind": "point", "point": struct.unpack("<2d", content[4:20])})
        elif kind in (3, 5):
            nparts, npoints = struct.unpack("<ii", content[36:44])
            starts = list(struct.unpack(f"<{nparts}i", content[44:44 + 4 * nparts])) + [npoints]
            base = 44 + 4 * nparts
            flat = struct.unpack(f"<{2 * npoints}d", content[base:base + 16 * npoints])
            parts = [[(flat[2 * k], flat[2 * k + 1]) for k in range(starts[p], starts[p + 1])]
                     for p in range(nparts)]
            out.append({"kind": "polyline" if kind == 3 else "polygon", "parts": parts})
        else:
            raise BuildError(f"shape type {kind} not admitted")
    return out


# --------------------------------------------------------------------------- field maps

class FieldMap:
    def __init__(self, role: str):
        self.doc = json.loads((ROOT / f"Data/FieldMaps/{role}.json").read_text())
        self.role = role
        self.namespace = self.doc["identity"]["namespace"]
        self.id_field = self.doc["identity"].get("field")

    def rule_for(self, field: str) -> tuple[dict, re.Match | None]:
        hits = []
        for rule in self.doc["rules"]:
            if "fields" in rule:
                if field in rule["fields"]:
                    hits.append((rule, None))
            else:
                m = re.fullmatch(rule["pattern"], field)
                if m:
                    hits.append((rule, m))
        if len(hits) != 1:
            raise BuildError(f"{self.role}.{field}: {len(hits)} rules (field map not admitted)")
        rule, m = hits[0]
        if rule.get("guard"):
            raise BuildError(f"{self.role}.{field}: guard rule matched; review before import")
        return rule, m

    @staticmethod
    def key(rule: dict, field: str, m: re.Match | None) -> str:
        target = rule["target"].replace("{field}", field)
        if "{1}" in target:
            group = m.group(1)
            if "localized" in target:
                group = LOCALE_TAGS.get(group.lower(), group.lower())
            target = target.replace("{1}", group)
        return target.replace("[", ".").replace("]", "")


def convert(text: str, kind: str, where: str):
    if kind == "string":
        return text
    try:
        value = float(text)
    except ValueError:
        raise BuildError(f"{where}: {text!r} is not a number")
    if not math.isfinite(value):
        raise BuildError(f"{where}: non-finite number")
    if kind == "integer":
        if value != int(value) or abs(value) >= 2 ** 63:
            raise BuildError(f"{where}: {text!r} is not an integer")
        return int(value)
    return value


# --------------------------------------------------------------------------- import

def dedupe(chain: list[tuple[float, float]]) -> tuple[list[tuple[float, float]], int]:
    out = [chain[0]]
    for p in chain[1:]:
        if p != out[-1]:
            out.append(p)
    return out, len(chain) - len(out)


def shoelace(ring) -> float:
    return inventory.shoelace([p[0] for p in ring], [p[1] for p in ring])


def import_layer(role: str, src: dict, scale: str, selection=None) -> dict:
    fmap = FieldMap(role)
    entry = src["entry"]
    cpg = src["blobs"]["cpg"].decode("ascii").strip().upper()
    encoding = {"UTF-8": "utf-8", "UTF8": "utf-8"}.get(cpg, "latin-1")
    names, rows = dbf_records(src["blobs"]["dbf"], encoding)
    shapes = shp_records(src["blobs"]["shp"])
    if len(rows) != len(shapes):
        raise BuildError(f"{role}: {len(rows)} attribute records for {len(shapes)} shapes")
    plan = {}
    for name in names:
        rule, m = fmap.rule_for(name)
        if rule["disposition"] == "runtime":
            plan[name] = (rule, m)
    receipt = Counter()
    excluded, evidence, overflow = [], [], []
    records = []
    for index, (row, shape) in enumerate(zip(rows, shapes)):
        if selection is not None and not selection(index, row):
            continue
        source_id = None
        if fmap.id_field:
            source_id = convert(row[fmap.id_field], "integer", f"{role}[{index}].{fmap.id_field}")
        if shape["kind"] == "null":
            excluded.append({"record": index, "sourceID": source_id, "reason": "null shape"})
            receipt["nullShapesExcluded"] += 1
            continue
        props, anchor = {}, {}
        for name, (rule, m) in plan.items():
            text = row[name]
            if text in rule.get("missing", []):
                continue
            where = f"{role}[{index}].{name}"
            if text and set(text) == {"*"}:
                if rule.get("overflow") != "absent":
                    raise BuildError(f"{where}: dBASE overflow without a declared disposition")
                overflow.append({"record": index, "sourceID": source_id, "field": name})
                receipt["overflowValuesAbsent"] += 1
                continue
            if rule["target"] == "labelAnchor":
                anchor[name] = convert(text, "number", where)
                continue
            props[FieldMap.key(rule, name, m)] = (rule["type"], convert(text, rule["type"], where))
        if anchor:
            x, y = anchor.get("LABEL_X"), anchor.get("LABEL_Y")
            if x is None or y is None or not (-180 <= x <= 180 and -90 <= y <= 90):
                raise BuildError(f"{role}[{index}]: label anchor is not a coordinate")
            props["labelAnchor.longitude"] = ("number", x)
            props["labelAnchor.latitude"] = ("number", y)
        part_class = props.get("featureClass", (None, None))[1]
        geometry = build_geometry(shape, role, index, receipt)
        records.append({"index": index, "sourceID": source_id, "props": props,
                        "geometry": geometry, "partClass": part_class})
    features = group(records, fmap, role, scale, receipt, evidence)
    for f in features:
        receipt["vertices"] += vertex_count(f["geometry"])
    receipt["sourceRecords"] = len(rows) if selection is None else sum(
        1 for i, r in enumerate(rows) if selection(i, r))
    receipt["features"] = len(features)
    return {"role": role, "namespace": fmap.namespace, "features": features,
            "receipt": dict(sorted(receipt.items())), "excluded": excluded, "evidence": evidence, "overflow": overflow,
            "edges": {"n/a": "none"}.get(fmap.doc["geometry"]["edges"], fmap.doc["geometry"]["edges"]), "layerVersion": entry["layerVersion"],
            "sha256": src["sha256"]}


def build_geometry(shape: dict, role: str, index: int, receipt: Counter):
    if shape["kind"] == "point":
        return ("point", shape["point"])
    if shape["kind"] == "polyline":
        parts = []
        for part in shape["parts"]:
            chain, removed = dedupe(part)
            receipt["duplicateVerticesRemoved"] += removed
            if len(chain) < 2:
                raise BuildError(f"{role}[{index}]: path part collapses below two positions")
            parts.append(chain)
        return ("paths", parts)
    # Polygon: clockwise rings are shells, counter-clockwise rings are holes. The
    # shapefile does not promise that a hole follows its shell, so every hole goes
    # to the smallest shell that contains it (planar test in source longitude/latitude).
    shells, holes = [], []
    for ring in shape["parts"]:
        chain, removed = dedupe(ring)
        receipt["duplicateVerticesRemoved"] += removed
        if len(chain) < 4 or chain[0] != chain[-1]:
            raise BuildError(f"{role}[{index}]: ring degenerate after duplicate removal")
        area = shoelace(chain)
        if area == 0:
            raise BuildError(f"{role}[{index}]: zero-area ring")
        (shells if area < 0 else holes).append((chain, len(shells) - 1))
    if not shells:
        raise BuildError(f"{role}[{index}]: holes without a shell")
    boxes = [ring_bounds(c) for c, _ in shells]
    polygons = [[list(reversed(c))] for c, _ in shells]   # shapefile winding -> interior-left
    for hole, preceding in holes:
        hb = ring_bounds(hole)
        owners = [i for i, (c, _) in enumerate(shells)
                  if boxes[i][0] <= hb[0] and hb[2] <= boxes[i][2] and boxes[i][1] <= hb[1] and hb[3] <= boxes[i][3]
                  and ring_inside(hole, c)]
        if not owners:
            raise BuildError(f"{role}[{index}]: hole is inside no shell")
        owner = min(owners, key=lambda i: abs(shoelace(shells[i][0])))
        if owner != preceding:
            receipt["holesReassigned"] += 1
        polygons[owner].append(list(reversed(hole)))
    receipt["ringsReversed"] += len(shells) + len(holes)
    return ("polygons", polygons)


def ring_bounds(ring) -> tuple[float, float, float, float]:
    xs = [p[0] for p in ring]
    ys = [p[1] for p in ring]
    return (min(xs), min(ys), max(xs), max(ys))


def point_in_ring(p, ring) -> bool | None:
    """Even-odd test; None when p lies on the ring."""
    x, y = p
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        (xi, yi), (xj, yj) = ring[i], ring[j]
        if (xi, yi) == (x, y):
            return None
        if (yi > y) != (yj > y):
            xc = (xj - xi) * (y - yi) / (yj - yi) + xi
            if xc == x:
                return None
            if x < xc:
                inside = not inside
        j = i
    return inside


def ring_inside(hole, shell) -> bool:
    """The first hole vertex that is not on the shell decides (holes may touch their shell)."""
    for p in hole[:-1]:
        r = point_in_ring(p, shell)
        if r is not None:
            return r
    return False


def vertex_count(geometry) -> int:
    kind, value = geometry
    if kind == "point":
        return 1
    if kind == "paths":
        return sum(len(p) for p in value)
    return sum(len(r) for poly in value for r in poly)


def group(records, fmap: FieldMap, role, scale, receipt, evidence) -> list[dict]:
    """One feature per identity. Duplicate source IDs are merged only where the field map says so."""
    if fmap.id_field is None:
        return [{"key": f"{fmap.namespace}/{scale}/{r['index']}", "sourceID": None,
                 "records": [r["index"]], "props": r["props"], "geometry": r["geometry"],
                 "partClasses": part_classes(r)} for r in records]
    by_id: dict[int, list[dict]] = {}
    for r in records:
        by_id.setdefault(r["sourceID"], []).append(r)
    grouped = fmap.doc["identity"]["duplicates"].startswith("grouped")
    out = []
    for sid in sorted(by_id):
        members = by_id[sid]
        if len(members) > 1 and not grouped:
            raise BuildError(f"{role}: duplicate {fmap.id_field} {sid} and no grouping decision")
        if role == "lakes":
            primary = min(members, key=lambda r: (r["props"].get("cartography.scalerank", ("", math.inf))[1], r["index"]))
        else:
            primary = members[0]
        props = dict(primary["props"])
        for other in members:
            if other is primary:
                continue
            for key in sorted(set(props) | set(other["props"])):
                a, b = props.get(key), other["props"].get(key)
                if a == b or key == "featureClass":
                    continue
                if role == "lakes" and key == "cartography.scalerank":
                    continue  # primary carries the smallest scalerank
                if role == "lakes" and key == "names.label" and b is not None:
                    if props.get("names.variants.alias", (None, b[1]))[1] != b[1]:
                        raise BuildError(f"{role} {sid}: more than one alias")
                    props["names.variants.alias"] = ("string", b[1])
                    continue
                evidence.append({"sourceID": sid, "record": other["index"], "key": key,
                                 "value": None if b is None else b[1],
                                 "kept": None if a is None else a[1]})
        if len(members) > 1:
            receipt["groupedIdentities"] += 1
            receipt["groupedRecords"] += len(members)
        kinds = {m["geometry"][0] for m in members}
        if len(kinds) != 1:
            raise BuildError(f"{role} {sid}: mixed geometry kinds")
        kind = kinds.pop()
        if kind == "point":
            if len(members) != 1:
                raise BuildError(f"{role} {sid}: grouped points not admitted")
            geometry = members[0]["geometry"]
        else:
            geometry = (kind, [p for m in members for p in m["geometry"][1]])
        out.append({"key": f"{fmap.namespace}:{sid}", "sourceID": sid,
                    "records": [m["index"] for m in members], "props": props,
                    "geometry": geometry,
                    "partClasses": [c for m in members for c in part_classes(m)]})
    return out


def part_classes(r) -> list:
    kind, value = r["geometry"]
    return [r["partClass"]] * len(value) if kind == "paths" else []


# --------------------------------------------------------------------------- encode

class Strings:
    def __init__(self):
        self.values: set[str] = set()

    def add(self, s: str) -> None:
        self.values.add(s)

    def freeze(self) -> None:
        self.ordered = sorted(self.values, key=lambda s: s.encode("utf-8"))
        self.index = {s: i for i, s in enumerate(self.ordered)}

    def encode(self) -> bytes:
        blobs = [s.encode("utf-8") for s in self.ordered]
        offsets, total = [], 0
        for b in blobs:
            offsets.append(total)
            total += len(b)
        offsets.append(total)
        return (struct.pack("<I", len(blobs)) + struct.pack(f"<{len(offsets)}I", *offsets)
                + b"".join(blobs))


def name_entries(layers) -> list[tuple[str, int, int, str]]:
    entries = []
    for li, layer in enumerate(layers):
        for fi, f in enumerate(layer["features"]):
            for key, (kind, value) in f["props"].items():
                if key.startswith("names.") and kind == "string":
                    entries.append((unicodedata.normalize("NFC", value), li, fi, key))
    entries.sort(key=lambda e: (e[0].encode("utf-8"), e[1], e[2], e[3].encode("utf-8")))
    return entries


def encode_pack(profile: str, scale: str, layers: list[dict]) -> tuple[bytes, dict]:
    strings = Strings()
    for layer in layers:
        keys = {}
        for f in layer["features"]:
            strings.add(f["key"])
            for key, (kind, value) in f["props"].items():
                if keys.setdefault(key, kind) != kind:
                    raise BuildError(f"{layer['role']}.{key}: mixed value types")
                if kind == "string":
                    strings.add(value)
            for c in f["partClasses"]:
                if c is not None:
                    strings.add(c)
        layer["keys"] = sorted(keys.items(), key=lambda kv: kv[0].encode("utf-8"))
    entries = name_entries(layers)
    for e in entries:
        strings.add(e[0])
        strings.add(e[3])
    strings.freeze()
    sections = [("strings", strings.encode())]
    for layer in layers:
        sections.append((f"layer:{layer['role']}", encode_layer(layer, strings)))
    names = bytearray(struct.pack("<I", len(entries)))
    for text, li, fi, key in entries:
        names += struct.pack("<IHHII", strings.index[text], li, 0, fi, strings.index[key])
    sections.append(("names", bytes(names)))

    roster = json.loads(inventory.ROSTER.read_text())
    offset, section_meta = 0, []
    for name, blob in sections:
        section_meta.append({"name": name, "offset": offset, "length": len(blob),
                             "sha256": hashlib.sha256(blob).hexdigest()})
        offset += len(blob)
    manifest = {
        "format": FORMAT,
        "id": PROFILES[profile]["file"].rsplit(".", 1)[0],
        "profile": profile, "detail": scale, "coverage": "world" if profile != "fixture" else "fixture subset",
        "provider": "natural-earth", "release": roster["release"], "sourceCommit": roster["commit"],
        "license": roster["license"], "attribution": roster["attribution"],
        "worldview": "Natural Earth default (de facto); per-viewpoint fields preserved as properties",
        "builder": {"tool": "Tools/NaturalEarthPack/build_pack.py", "version": TOOL_VERSION},
        "layers": [{
            "role": l["role"], "namespace": l["namespace"], "layerVersion": l["layerVersion"],
            "geometry": layer_geometry(l), "edges": "none" if layer_geometry(l) == "point" else l["edges"],
            "features": len(l["features"]), "vertices": l["receipt"].get("vertices", 0),
            "bounds": bounds(l),
            "properties": [{"key": k, "type": t} for k, t in l["keys"]],
            "source": {"shp": l["sha256"]["shp"], "dbf": l["sha256"]["dbf"]},
        } for l in layers],
        "sections": section_meta,
        "strings": len(strings.ordered), "names": len(entries),
    }
    head = canonical(manifest).encode("utf-8")
    data = (MAGIC + struct.pack("<HHI", FORMAT_MAJOR, FORMAT_MINOR, len(head)) + head
            + b"".join(blob for _, blob in sections))
    return data, manifest


def layer_geometry(layer) -> str:
    kinds = {f["geometry"][0] for f in layer["features"]}
    if len(kinds) > 1:
        raise BuildError(f"{layer['role']}: mixed geometry kinds {kinds}")
    return kinds.pop() if kinds else "none"


def bounds(layer):
    xs, ys = [], []
    for f in layer["features"]:
        kind, value = f["geometry"]
        pts = [value] if kind == "point" else (
            [p for part in value for p in part] if kind == "paths" else
            [p for poly in value for ring in poly for p in ring])
        if pts:
            xs.append(min(p[0] for p in pts)); xs.append(max(p[0] for p in pts))
            ys.append(min(p[1] for p in pts)); ys.append(max(p[1] for p in pts))
    return [min(xs), min(ys), max(xs), max(ys)] if xs else None


def encode_layer(layer, strings: Strings) -> bytes:
    key_index = {k: i for i, (k, _) in enumerate(layer["keys"])}
    blobs = []
    for f in layer["features"]:
        kind, value = f["geometry"]
        b = bytearray()
        flags = 1 if f["sourceID"] is not None else 0
        props = sorted(f["props"].items(), key=lambda kv: key_index[kv[0]])
        b += struct.pack("<BBH", GEOMETRY_KIND[kind], flags, len(props))
        if f["sourceID"] is not None:
            b += struct.pack("<q", f["sourceID"])
        b += struct.pack("<I", strings.index[f["key"]])
        b += struct.pack("<I", len(f["records"])) + struct.pack(f"<{len(f['records'])}I", *f["records"])
        for key, (t, v) in props:
            b += struct.pack("<H", key_index[key])
            if t == "string":
                b += struct.pack("<I", strings.index[v])
            elif t == "integer":
                b += struct.pack("<q", v)
            else:
                b += struct.pack("<d", v)
        if kind == "point":
            b += struct.pack("<2d", *value)
        elif kind == "paths":
            b += struct.pack("<I", len(value))
            for part, cls in zip(value, f["partClasses"]):
                b += struct.pack("<II", NONE32 if cls is None else strings.index[cls], len(part))
                b += struct.pack(f"<{2 * len(part)}d", *[c for p in part for c in p])
        elif kind == "polygons":
            b += struct.pack("<I", len(value))
            for poly in value:
                b += struct.pack("<I", len(poly))
                for ring in poly:
                    b += struct.pack("<I", len(ring))
                    b += struct.pack(f"<{2 * len(ring)}d", *[c for p in ring for c in p])
        blobs.append(bytes(b))
    head = 4 + 4 * (len(blobs) + 1)
    offsets, pos = [], head
    for blob in blobs:
        offsets.append(pos)
        pos += len(blob)
    offsets.append(pos)
    return struct.pack("<I", len(blobs)) + struct.pack(f"<{len(offsets)}I", *offsets) + b"".join(blobs)


def canonical(value) -> str:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False)


# --------------------------------------------------------------------------- read-back

def decode_pack(data: bytes) -> tuple[dict, list[list[dict]]]:
    """Independent reader for the round-trip check (mirrors docs/pack-format.md)."""
    if data[:8] != MAGIC:
        raise BuildError("read-back: magic")
    major, minor, mlen = struct.unpack_from("<HHI", data, 8)
    manifest = json.loads(data[16:16 + mlen].decode("utf-8"))
    body = 16 + mlen
    sec = {s["name"]: data[body + s["offset"]:body + s["offset"] + s["length"]] for s in manifest["sections"]}
    for s in manifest["sections"]:
        if hashlib.sha256(sec[s["name"]]).hexdigest() != s["sha256"]:
            raise BuildError(f"read-back: section {s['name']} hash")
    raw = sec["strings"]
    n, = struct.unpack_from("<I", raw, 0)
    offs = struct.unpack_from(f"<{n + 1}I", raw, 4)
    base = 4 + 4 * (n + 1)
    strings = [raw[base + offs[i]:base + offs[i + 1]].decode("utf-8") for i in range(n)]
    layers = []
    for info in manifest["layers"]:
        blob = sec[f"layer:{info['role']}"]
        keys = info["properties"]
        count, = struct.unpack_from("<I", blob, 0)
        table = struct.unpack_from(f"<{count + 1}I", blob, 4)
        features = []
        for i in range(count):
            pos = table[i]
            kind, flags, nprops = struct.unpack_from("<BBH", blob, pos); pos += 4
            sid = None
            if flags & 1:
                sid, = struct.unpack_from("<q", blob, pos); pos += 8
            key, nrec = struct.unpack_from("<II", blob, pos); pos += 8
            records = list(struct.unpack_from(f"<{nrec}I", blob, pos)); pos += 4 * nrec
            props = {}
            for _ in range(nprops):
                k, = struct.unpack_from("<H", blob, pos); pos += 2
                t = keys[k]["type"]
                if t == "string":
                    v, = struct.unpack_from("<I", blob, pos); v = strings[v]; pos += 4
                elif t == "integer":
                    v, = struct.unpack_from("<q", blob, pos); pos += 8
                else:
                    v, = struct.unpack_from("<d", blob, pos); pos += 8
                props[keys[k]["key"]] = (t, v)
            def chain(pos):
                m, = struct.unpack_from("<I", blob, pos)
                flat = struct.unpack_from(f"<{2 * m}d", blob, pos + 4)
                return [(flat[2 * j], flat[2 * j + 1]) for j in range(m)], pos + 4 + 16 * m
            classes = []
            if kind == 1:
                geometry = ("point", struct.unpack_from("<2d", blob, pos)); pos += 16
            elif kind == 2:
                parts, = struct.unpack_from("<I", blob, pos); pos += 4
                value = []
                for _ in range(parts):
                    cls, = struct.unpack_from("<I", blob, pos)
                    classes.append(None if cls == NONE32 else strings[cls])
                    c, pos = chain(pos + 4)
                    value.append(c)
                geometry = ("paths", value)
            else:
                polys, = struct.unpack_from("<I", blob, pos); pos += 4
                value = []
                for _ in range(polys):
                    rings, = struct.unpack_from("<I", blob, pos); pos += 4
                    poly = []
                    for _ in range(rings):
                        c, pos = chain(pos)
                        poly.append(c)
                    value.append(poly)
                geometry = ("polygons", value)
            if pos != table[i + 1]:
                raise BuildError(f"read-back: {info['role']}[{i}] length")
            features.append({"key": strings[key], "sourceID": sid, "records": records, "props": props,
                             "geometry": geometry, "partClasses": classes})
        layers.append(features)
    return manifest, layers


def round_trip(data: bytes, layers: list[dict]) -> None:
    """Fails unless every imported feature reads back bit-identically."""
    _, decoded = decode_pack(data)
    for layer, features in zip(layers, decoded):
        if len(features) != len(layer["features"]):
            raise BuildError(f"read-back: {layer['role']} feature count")
        for a, b in zip(layer["features"], features):
            for field in ("key", "sourceID", "records", "props", "partClasses"):
                if a[field] != b[field]:
                    raise BuildError(f"read-back: {layer['role']} {a['key']} {field}")
            if pack_bits(a["geometry"]) != pack_bits(b["geometry"]):
                raise BuildError(f"read-back: {layer['role']} {a['key']} geometry")


def pack_bits(geometry) -> bytes:
    """Geometry as exact IEEE-754 bits, so -0.0 and 0.0 are told apart."""
    kind, value = geometry
    flat = (list(value) if kind == "point" else
            [c for part in value for p in part for c in p] if kind == "paths" else
            [c for poly in value for ring in poly for p in ring for c in p])
    shape = ([] if kind == "point" else [len(p) for p in value] if kind == "paths" else
             [len(r) for poly in value for r in [*poly, []]])
    return kind.encode() + struct.pack(f"<{len(shape)}I", *shape) + struct.pack(f"<{len(flat)}d", *flat)


# --------------------------------------------------------------------------- profiles

def fixture_selection(role: str, sources: dict):
    """Deterministic subset: SC01 countries, their places, and a few features per other layer."""
    if role == "admin0-countries":
        return lambda i, row: row["ADM0_A3"] in FIXTURE_COUNTRIES
    if role == "populated-places":
        return lambda i, row: row["ADM0_A3"] in FIXTURE_COUNTRIES
    if role == "rivers-lake-centerlines":
        # Every record of the first grouped river, the null shape, and two plain rivers.
        _, rows = dbf_records(sources[role]["blobs"]["dbf"], "utf-8")
        counts = Counter(r["ne_id"] for r in rows)
        dup = sorted((int(k) for k, v in counts.items() if v > 1))[0]
        shapes = shp_records(sources[role]["blobs"]["shp"])
        null = next(i for i, s in enumerate(shapes) if s["kind"] == "null")
        plain = [i for i, r in enumerate(rows) if counts[r["ne_id"]] == 1][:2]
        chosen = {i for i, r in enumerate(rows) if int(r["ne_id"]) == dup} | {null, *plain}
        return lambda i, row: i in chosen
    if role == "lakes":
        _, rows = dbf_records(sources[role]["blobs"]["dbf"], "utf-8")
        chosen = {i for i, r in enumerate(rows) if r["ne_id"] == "1159124029"} | set(range(FIXTURE_LIMIT))
        return lambda i, row: i in chosen
    return lambda i, row: i < FIXTURE_LIMIT


def build_profile(profile: str, cache: Path) -> tuple[bytes, dict, dict]:
    scale = PROFILES[profile]["scale"]
    sources = load_sources(cache, scale)
    roster = json.loads(inventory.ROSTER.read_text())
    layers = []
    for entry in roster["layers"]:
        role = entry["role"]
        selection = fixture_selection(role, sources) if profile == "fixture" else None
        layers.append(import_layer(role, sources[role], scale, selection))
    data, manifest = encode_pack(profile, scale, layers)
    round_trip(data, layers)
    receipt = {
        "schema": "swift-cartography/pack-receipt@1",
        "id": manifest["id"], "file": PROFILES[profile]["file"], "format": FORMAT,
        "formatVersion": f"{FORMAT_MAJOR}.{FORMAT_MINOR}",
        "builder": manifest["builder"], "profile": profile, "detail": scale,
        "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
        "strings": manifest["strings"], "names": manifest["names"],
        "sourceLock": hashlib.sha256((ROOT / "Data/SourceLocks/natural-earth.json").read_bytes()).hexdigest(),
        "layers": [{
            "role": l["role"], "layerVersion": l["layerVersion"], **l["receipt"],
            "sectionBytes": next(s["length"] for s in manifest["sections"] if s["name"] == f"layer:{l['role']}"),
            "propertyCoverage": coverage(l),
            "excluded": l["excluded"], "evidence": l["evidence"], "overflow": l["overflow"],
        } for l in layers],
        "sections": manifest["sections"],
    }
    return data, receipt, manifest


def coverage(layer) -> dict:
    counts = Counter()
    for f in layer["features"]:
        counts.update(f["props"].keys())
    return dict(sorted(counts.items(), key=lambda kv: kv[0].encode("utf-8")))


def report(receipts: dict[str, dict]) -> str:
    lines = ["# SC04 offline catalog: Natural Earth packs", "",
             "Generated by `Tools/NaturalEarthPack/build_pack.py` from the locked sources and the "
             "admitted field maps. Format: [docs/pack-format.md](../docs/pack-format.md). "
             "Load, memory and decoder measurements: [SC04-offline-catalog.md](SC04-offline-catalog.md).", ""]
    lines += ["| Pack | Bytes | SHA-256 | Features | Vertices | Strings | Name entries |",
              "| --- | ---: | --- | ---: | ---: | ---: | ---: |"]
    for p, r in receipts.items():
        lines.append(f"| {r['id']} | {r['bytes']:,} | `{r['sha256'][:16]}…` | "
                     f"{sum(l['features'] for l in r['layers']):,} | "
                     f"{sum(l.get('vertices', 0) for l in r['layers']):,} | {r['strings']:,} | {r['names']:,} |")
    for p, r in receipts.items():
        lines += ["", f"## {r['id']}", "",
                  "| Layer | Source records | Features | Vertices | Section bytes | Grouped IDs | Duplicates removed | Rings reversed | Holes reassigned | Excluded | Evidence |",
                  "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
        for l in r["layers"]:
            lines.append(f"| {l['role']} | {l['sourceRecords']:,} | {l['features']:,} | {l.get('vertices', 0):,} | "
                         f"{l['sectionBytes']:,} | {l.get('groupedIdentities', 0)} | {l.get('duplicateVerticesRemoved', 0)} | "
                         f"{l.get('ringsReversed', 0):,} | {l.get('holesReassigned', 0)} | {len(l['excluded'])} | {len(l['evidence'])} |")
    return "\n".join(lines) + "\n"


def dumps(value) -> str:
    return json.dumps(value, indent=2, ensure_ascii=False, allow_nan=False) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--cache", type=Path, default=Path(os.environ.get("TMPDIR", "/tmp")) / "natural-earth-cache")
    parser.add_argument("--out", type=Path, default=Path(os.environ.get("TMPDIR", "/tmp")) / "cartography-packs")
    parser.add_argument("--profile", action="append", choices=sorted(PROFILES))
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--emit-only", action="store_true", help="write only the pack files to --out")
    args = parser.parse_args()
    profiles = args.profile or ["standard", "detail", "fixture"]
    receipts, problems = {}, []
    for profile in profiles:
        data, receipt, _ = build_profile(profile, args.cache)
        args.out.mkdir(parents=True, exist_ok=True)
        (args.out / PROFILES[profile]["file"]).write_bytes(data)
        if args.emit_only:
            continue
        if args.check:
            # Second clean build: a separate process, another hash seed, an empty output directory.
            with tempfile.TemporaryDirectory() as other:
                env = dict(os.environ, PYTHONHASHSEED="12345")
                subprocess.run([sys.executable, __file__, "--emit-only", "--profile", profile,
                                "--cache", str(args.cache), "--out", other], check=True, env=env)
                if Path(other, PROFILES[profile]["file"]).read_bytes() != data:
                    problems.append(f"{profile}: two clean builds differ")
        receipts[profile] = receipt
        outputs = {f"Data/PackManifests/{receipt['id']}.json": dumps(receipt)}
        if profile == "fixture":
            outputs[str(FIXTURE_PACK.relative_to(ROOT))] = data
        for rel, content in outputs.items():
            path = ROOT / rel
            blob = content if isinstance(content, bytes) else content.encode("utf-8")
            if args.check:
                if not path.exists() or path.read_bytes() != blob:
                    problems.append(f"{rel} is stale")
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(blob)
        print(f"{receipt['id']}: {receipt['bytes']:,} bytes sha256 {receipt['sha256']}")
    if set(profiles) == set(PROFILES) and not args.emit_only:
        rel = "Reports/SC04-packs.md"
        text = report(receipts)
        if args.check:
            if (ROOT / rel).read_text() != text:
                problems.append(f"{rel} is stale")
        else:
            (ROOT / rel).write_text(text)
    for p in problems:
        print("FAIL", p, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except BuildError as error:
        print(f"build error: {error}", file=sys.stderr)
        sys.exit(2)
