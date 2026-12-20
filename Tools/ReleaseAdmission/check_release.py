#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""SC08 release-candidate gate (static part, Python standard library only).

Checks that what a release states agrees with what the repository holds:

1. VERSION is MAJOR.MINOR.PATCH and MapDiagramEngine.engineVersion and
   docs/diagram-engine.md name the same version.
2. Package.resolved pins exactly the packages of
   Data/ReleaseAdmission/dependencies.json (identity, version, revision), and
   the manifest gives package dependencies only to the products listed there.
   With resolved checkouts present, bundled resource sizes match as well.
3. Every library product of Package.swift has a row in docs/support.md and
   in the README product table; the tools version matches docs/support.md.
4. Every source lock has a section in THIRD_PARTY_NOTICES.md.
5. Every library module has a public API listing in API/ (the listing itself
   is compared by Tools/APIAudit/api_audit.py --check, which needs Swift).

    python3 Tools/ReleaseAdmission/check_release.py
"""
import json
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
failures: list[str] = []


def fail(message: str) -> None:
    failures.append(message)


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def check_version() -> str:
    version = read("VERSION").strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?", version):
        fail(f"VERSION: '{version}' is not MAJOR.MINOR.PATCH")
    engine = re.search(r'engineVersion = "swift-cartography-([^"]+)"', read("Sources/MapDiagrams/MapDiagramEngine.swift"))
    if not engine or engine.group(1) != version:
        fail(f"MapDiagramEngine.engineVersion is {engine.group(1) if engine else 'missing'}, VERSION is {version}")
    if f"swift-cartography-{version}+" not in read("docs/diagram-engine.md"):
        fail(f"docs/diagram-engine.md does not name engine version swift-cartography-{version}")
    return version


def manifest_products(manifest: str) -> list[str]:
    return re.findall(r'\.library\(name: "([^"]+)"', manifest)


def check_dependencies(manifest: str) -> None:
    receipt = json.loads(read("Data/ReleaseAdmission/dependencies.json"))
    pins = {p["identity"]: p for p in json.loads(read("Package.resolved"))["pins"]}
    listed = {p["identity"]: p for p in receipt["packages"]}
    for ident in sorted(set(pins) | set(listed)):
        if ident not in listed:
            fail(f"Package.resolved pins {ident}, which dependencies.json does not list")
            continue
        if ident not in pins:
            fail(f"dependencies.json lists {ident}, which Package.resolved does not pin")
            continue
        state, entry = pins[ident]["state"], listed[ident]
        for key in ("version", "revision"):
            if state.get(key) != entry[key]:
                fail(f"{ident}: Package.resolved {key} {state.get(key)} != dependencies.json {entry[key]}")
        if not entry.get("license"):
            fail(f"{ident}: no licence recorded")
        checkout = ROOT / ".build" / "checkouts"
        for resource in entry["bundledResources"]:
            folders = [d for d in checkout.glob("*/Sources/" + resource["target"] + "/Resources")] if checkout.exists() else []
            if folders:
                size = sum(f.stat().st_size for f in folders[0].rglob("*") if f.is_file())
                if size != resource["bytes"]:
                    fail(f"{ident}: {resource['target']} resources are {size} bytes, dependencies.json says {resource['bytes']}")
    products = manifest_products(manifest)
    declared = set(receipt["productsWithDependencies"]) | set(receipt["productsWithoutDependencies"])
    if set(products) != declared:
        fail(f"dependencies.json products {sorted(declared)} differ from the manifest's {sorted(products)}")
    # Package products may appear only in targets that serve the products allowed to carry them.
    for target, body in re.findall(r'\.target\(name: "([^"]+)",(.*?)\]\)', manifest, re.S):
        if ".product(" in body and target not in receipt["productsWithDependencies"]:
            fail(f"target {target} uses a package dependency but its product is not in productsWithDependencies")


def check_products(manifest: str) -> None:
    support, readme = read("docs/support.md"), read("README.md")
    for product in manifest_products(manifest):
        if f"| `{product}` |" not in support:
            fail(f"docs/support.md has no row for product {product}")
        if f"| `{product}` |" not in readme:
            fail(f"README.md has no row for product {product}")
    tools = re.search(r"swift-tools-version:\s*([\d.]+)", manifest).group(1)
    if f"swift-tools-version {tools}" not in support:
        fail(f"docs/support.md does not state swift-tools-version {tools}")


def check_notices() -> None:
    notices = read("THIRD_PARTY_NOTICES.md")
    for lock in sorted((ROOT / "Data" / "SourceLocks").glob("*.json")):
        data = json.loads(lock.read_text())
        name = data.get("family") or data.get("provider")
        if not name:
            fail(f"{lock.name}: no family or provider to match a notice")
            continue
        if f"## {name}" not in notices:
            fail(f"THIRD_PARTY_NOTICES.md has no section for {name} ({lock.name})")
    if "## d3-geo" not in notices:
        fail("THIRD_PARTY_NOTICES.md has no d3-geo section")


def check_api_listings() -> None:
    sys.path.insert(0, str(ROOT / "Tools" / "APIAudit"))
    from api_audit import MODULES  # noqa: E402
    for module in MODULES:
        if not (ROOT / "API" / f"{module}.api").exists():
            fail(f"API/{module}.api is missing; run Tools/APIAudit/api_audit.py")


def main() -> int:
    manifest = read("Package.swift")
    version = check_version()
    check_dependencies(manifest)
    check_products(manifest)
    check_notices()
    check_api_listings()
    if failures:
        print("Release admission failed:", file=sys.stderr)
        for f in failures:
            print("  " + f, file=sys.stderr)
        return 1
    print(f"Release admission checks pass for {version}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
