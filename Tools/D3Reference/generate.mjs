// SPDX-License-Identifier: Apache-2.0
// Differential reference: streams pinned geometry through d3-geo 3.1.2 and
// records every planar stream event at full precision.
//   node generate.mjs          write Tests/CartographyProjectionTests/Fixtures/d3-reference.json
//   node generate.mjs --check  fail if the committed file differs
import * as d3 from "d3-geo";
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const root = join(dirname(fileURLToPath(import.meta.url)), "../..");
const ne = (code) => JSON.parse(readFileSync(join(root, `Tests/CartographyIOTests/Fixtures/ne_50m_admin_0_${code}.geojson`), "utf8"));
const version = JSON.parse(readFileSync(join(root, "Tools/D3Reference/node_modules/d3-geo/package.json"), "utf8")).version;

// Synthetic geometry in D3 winding (polygon interior to the right: exteriors clockwise).
const synthetic = {
  "seam-line": { type: "LineString", coordinates: [[170, -10], [-170, 10], [-150, 20]] },
  "polar-cap": { type: "Polygon", coordinates: [[[-180, 70], [-90, 70], [0, 70], [90, 70], [180, 70]].reverse()] },
  "box-with-hole": { type: "Polygon", coordinates: [
    [[-20, -20], [-20, 20], [20, 20], [20, -20], [-20, -20]],
    [[-5, -5], [5, -5], [5, 5], [-5, 5], [-5, -5]] ] },
  "big-box": { type: "Polygon", coordinates: [[[-60, -50], [-60, 50], [60, 50], [60, -50], [-60, -50]]] },
  "points": { type: "MultiPoint", coordinates: [[0, 0], [179.9, 45], [-120, -60], [90, 0]] },
  "meridian-over-pole": { type: "LineString", coordinates: [[10, 80], [-170, 80]] },
  "sphere": { type: "Sphere" },
};

const geometry = (name) => (name.startsWith("ne:") ? ne(name.slice(3)).geometry : synthetic[name]);

const profiles = {
  equirectangular: () => d3.geoEquirectangular(),
  equalEarth: () => d3.geoEqualEarth(),
  orthographic: () => d3.geoOrthographic(),
  naturalEarth1: () => d3.geoNaturalEarth1(),
  conicEqualArea: () => d3.geoConicEqualArea(),
  azimuthalEqualArea: () => d3.geoAzimuthalEqualArea(),
  azimuthalEquidistant: () => d3.geoAzimuthalEquidistant(),
};

const cases = [];
const add = (name, profile, options = {}) => cases.push({ geometry: name, profile, ...options });
for (const g of ["ne:fji", "ne:zaf", "ne:ata", "seam-line", "polar-cap", "box-with-hole", "points", "meridian-over-pole", "sphere"]) {
  add(g, "equirectangular");
  add(g, "equalEarth");
  add(g, "orthographic");
}
add("ne:rus", "equalEarth");
add("ne:fji", "equalEarth", { rotate: [-180, 0] });
add("ne:fji", "orthographic", { rotate: [-178, 17] });
add("ne:ata", "orthographic", { rotate: [0, 90] });
add("big-box", "orthographic", { rotate: [-80, -20, 10] });
add("polar-cap", "orthographic", { rotate: [30, -40] });
add("ne:zaf", "equalEarth", { center: [25, -29], scale: 1200, translate: [400, 250] });
add("big-box", "equalEarth", { clipExtent: [[300, 120], [620, 380]] });
add("box-with-hole", "equirectangular", { clipExtent: [[430, 200], [490, 260]] });
add("ne:rus", "orthographic", { rotate: [-100, -60], precision: 0.1 });
add("seam-line", "orthographic", { rotate: [180, 0], precision: 0 });
add("ne:zaf", "equalEarth", { fitExtent: [[10, 10], [790, 490]] });
add("ne:fji", "orthographic", { rotate: [-178, 17], fitExtent: [[0, 0], [400, 400]] });
// SC06 part 2: Natural Earth I, Albers conic equal-area, Lambert azimuthal equal-area.
for (const g of ["ne:fji", "ne:zaf", "ne:ata", "seam-line", "polar-cap", "box-with-hole", "points", "meridian-over-pole", "sphere"]) {
  add(g, "naturalEarth1");
  add(g, "conicEqualArea");
  add(g, "azimuthalEqualArea");
}
add("ne:rus", "naturalEarth1", { rotate: [-150, 0] });
add("ne:rus", "conicEqualArea", { parallels: [50, 70], rotate: [-100, 0], center: [0, 62] });
add("ne:zaf", "conicEqualArea", { parallels: [-35, -20], rotate: [-25, 0], fitExtent: [[10, 10], [790, 490]] });
add("big-box", "conicEqualArea", { parallels: [-20, 20] });
add("ne:ata", "azimuthalEqualArea", { rotate: [0, 90], fitExtent: [[10, 10], [490, 490]] });
add("polar-cap", "azimuthalEqualArea", { rotate: [0, -90] });
add("ne:fji", "azimuthalEqualArea", { rotate: [-178, 17], precision: 0.1 });
add("ne:rus", "azimuthalEqualArea", { rotate: [-100, -90], clipExtent: [[200, 50], [760, 450]] });
add("ne:ata", "azimuthalEqualArea", { rotate: [0, -90], clipAngle: 170 });
add("sphere", "azimuthalEqualArea", { rotate: [0, -90], clipAngle: 170 });
for (const g of ["ne:fji", "ne:zaf", "box-with-hole", "points", "meridian-over-pole", "sphere"]) {
  add(g, "azimuthalEquidistant", { rotate: [-13, -52] });
}
add("ne:ata", "azimuthalEquidistant", { rotate: [0, 90], fitExtent: [[10, 10], [490, 490]] });
add("ne:ata", "azimuthalEquidistant", { rotate: [0, -90], clipAngle: 170 });

function configure(c) {
  const p = profiles[c.profile]();
  if (c.parallels) p.parallels(c.parallels);
  if (c.clipAngle) p.clipAngle(c.clipAngle);
  if (c.rotate) p.rotate(c.rotate);
  if (c.center) p.center(c.center);
  if (c.scale) p.scale(c.scale);
  if (c.translate) p.translate(c.translate);
  if (c.precision !== undefined) p.precision(c.precision);
  if (c.clipExtent) p.clipExtent(c.clipExtent);
  if (c.fitExtent) p.fitExtent(c.fitExtent, geometry(c.geometry));
  return p;
}

function record(p, object) {
  const events = [];
  const sink = {
    point(x, y) { events.push([x, y]); },
    lineStart() { events.push("ls"); },
    lineEnd() { events.push("le"); },
    polygonStart() { events.push("ps"); },
    polygonEnd() { events.push("pe"); },
    sphere() { events.push("sphere"); },
  };
  d3.geoStream(object, p.stream(sink));
  return events;
}

const out = {
  schema: "swift-cartography/d3-reference@1",
  generator: "Tools/D3Reference/generate.mjs",
  d3Geo: version,
  note: "Polygon geometry in D3 winding (Natural Earth shapefile order); every edge a great-circle arc.",
  cases: cases.map((c) => {
    const p = configure(c);
    return { ...c, scaleOut: p.scale(), translateOut: p.translate(), events: record(p, geometry(c.geometry)) };
  }),
  geometry: synthetic,
};
const text = JSON.stringify(out) + "\n";
const target = join(root, "Tests/CartographyProjectionTests/Fixtures/d3-reference.json");
if (process.argv.includes("--check")) {
  const committed = readFileSync(target, "utf8");
  if (committed !== text) { console.error("d3-reference.json differs from a fresh run"); process.exit(1); }
  console.log("OK");
} else {
  writeFileSync(target, text);
  console.log(`wrote ${cases.length} cases, ${text.length} bytes`);
}
