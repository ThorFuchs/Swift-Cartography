#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""SC03 admission check: every source field and finding has an explicit disposition.

Reads Data/FieldMaps/<role>.json and the generated Data/SourceInventory/ and fails when

  - a source field (at any scale) is matched by no rule or by more than one rule,
  - a rule names a field that exists at no scale, or a pattern matches nothing,
  - a runtime rule maps a field whose observed sentinel values are not declared
    in its `missing` list, or maps a number type onto a text column (or back),
  - a runtime numeric field holds dBASE overflow values (asterisks) and its rule
    does not declare `"overflow": "absent"`; each such field is also a finding,
  - an inventory finding has no disposition, or a disposition names no finding.

Writes Reports/SC03-admission.md. `--check` fails when the report is stale.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ROSTER = json.loads((Path(__file__).resolve().parent / "roster.json").read_text())
DISPOSITIONS = {"runtime", "evidence", "drop"}
NUMERIC = {"integer", "number"}


def rule_fields(rule: dict, names: list[str]) -> list[str]:
    if "fields" in rule:
        return [n for n in names if n in rule["fields"]]
    pattern = re.compile(rule["pattern"])
    return [n for n in names if pattern.fullmatch(n)]


def check() -> tuple[list[str], str]:
    errors: list[str] = []
    rows = []
    for layer in ROSTER["layers"]:
        role = layer["role"]
        fmap = json.loads((ROOT / "Data/FieldMaps" / f"{role}.json").read_text())
        inventories = {}
        for scale in ROSTER["scales"]:
            stem = f"ne_{scale}_{layer['name']}"
            inventories[scale] = json.loads((ROOT / "Data/SourceInventory" / scale / f"{stem}.json").read_text())
        fields: dict[str, dict[str, dict]] = {}
        for scale, inv in inventories.items():
            for f in inv["dbf"]["fields"]:
                fields.setdefault(f["name"], {})[scale] = f
        names = sorted(fields)
        matched: dict[str, list[int]] = {n: [] for n in names}
        derived: dict[str, list[str]] = {scale: [] for scale in inventories}
        counts = {d: 0 for d in DISPOSITIONS}
        for i, rule in enumerate(fmap["rules"]):
            label = f"{role} rule {i} ({rule.get('fields') or rule.get('pattern')})"
            if rule.get("disposition") not in DISPOSITIONS:
                errors.append(f"{label}: unknown disposition {rule.get('disposition')!r}")
                continue
            if rule["disposition"] != "runtime" and not rule.get("reason"):
                errors.append(f"{label}: {rule['disposition']} needs a reason")
            hits = rule_fields(rule, names)
            if "fields" in rule:
                for absent in sorted(set(rule["fields"]) - set(names)):
                    errors.append(f"{label}: field {absent} exists at no scale")
            elif not hits and not rule.get("guard"):
                errors.append(f"{label}: pattern matches no field")
            for name in hits:
                matched[name].append(i)
                counts[rule["disposition"]] += 1
                if rule["disposition"] != "runtime" and rule["disposition"] != "evidence":
                    continue
                declared = set(rule.get("missing", []))
                for scale, f in fields[name].items():
                    undeclared = set(f.get("sentinelCounts", {})) - declared
                    if undeclared:
                        errors.append(f"{label}: {scale} {name} has undeclared sentinels {sorted(undeclared)}")
                    if rule["disposition"] == "runtime":
                        numeric_column = f["type"] in "NF"
                        if rule["type"] in NUMERIC and not numeric_column:
                            errors.append(f"{label}: {scale} {name} is a {f['type']} column, not numeric")
                        if rule["type"] == "string" and numeric_column:
                            errors.append(f"{label}: {scale} {name} is numeric, mapped as string")
                        if f["empty"] and "" not in declared:
                            errors.append(f"{label}: {scale} {name} has {f['empty']} empty values; declare \"\" as missing")
                        if f.get("nonNumeric"):
                            derived[scale].append(f"numericOverflow {name}: {f['nonNumeric']}")
                            if rule.get("overflow") != "absent":
                                errors.append(f"{label}: {scale} {name} has {f['nonNumeric']} overflow values; declare \"overflow\": \"absent\"")
        for name, hits in matched.items():
            if not hits:
                errors.append(f"{role}: field {name} has no disposition")
            elif len(hits) > 1:
                errors.append(f"{role}: field {name} matched by rules {hits}")
        dispositions = {(d["scale"], d["finding"]): d for d in fmap.get("findings", [])}
        open_items = 0
        for scale, inv in inventories.items():
            for finding in inv["checks"] + sorted(derived[scale]):
                d = dispositions.pop((scale, finding), None)
                if d is None:
                    errors.append(f"{role}: {scale} finding without disposition: {finding}")
                elif d.get("status") != "resolved":
                    open_items += 1
        for (scale, finding) in dispositions:
            errors.append(f"{role}: disposition for a finding the inventory does not report: {scale} {finding}")
        rows.append((role, len(names), counts, len(fmap.get("findings", [])), open_items, fmap))
    return errors, report(rows)


def report(rows) -> str:
    lines = [
        "# SC03 — Natural Earth admission (field maps)",
        "",
        "Generated by `Tools/NaturalEarthInventory/check_field_maps.py` from [`Data/FieldMaps/`](../Data/FieldMaps/) "
        "and the [inventory](SC03-natural-earth-inventory.md). Do not edit by hand.",
        "",
        "Every source field of the nine-layer roster, at 50m and 10m, has exactly one disposition: **runtime** "
        "(normalized into the pack, with type and declared missing-value sentinels), **evidence** (kept in the importer "
        "audit, not in the pack) or **drop** (not carried, with a reason). Every inventory finding has a recorded decision.",
        "",
        "| Layer | Source fields | Runtime | Evidence | Drop | Findings decided | Open |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for role, total, counts, findings, open_items, _ in rows:
        lines.append(f"| {role} | {total} | {counts['runtime']} | {counts['evidence']} | {counts['drop']} | {findings} | {open_items} |")
    lines += ["", "## Decisions on findings", ""]
    for role, *_, fmap in rows:
        for d in fmap.get("findings", []):
            lines.append(f"- **{role} {d['scale']}** — {d['finding']}: {d['disposition']}")
    lines += ["", "## Geometry and identity policy", ""]
    for role, *_, fmap in rows:
        g, ident = fmap["geometry"], fmap["identity"]
        lines.append(f"- **{role}**: {g['source']} → {g['target']}; identity `{ident['field']}` "
                     f"({ident['namespace']}), duplicates: {ident['duplicates']}.")
    lines += ["", "Ring orientation, duplicate-vertex removal and null-shape exclusion are counted in each pack receipt "
              "(SC04); no other repair is admitted.", ""]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    errors, text = check()
    for e in errors:
        print("FAIL", e)
    path = ROOT / "Reports/SC03-admission.md"
    if args.check:
        if not path.exists() or path.read_text() != text:
            errors.append("stale")
            print("FAIL Reports/SC03-admission.md is stale")
    elif not errors:
        path.write_text(text)
    print("OK" if not errors else f"{len(errors)} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
