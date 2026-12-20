// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyMap

// No catalog: an author polygon on an Equal Earth world.
let ring = try [(-10.0, -10.0), (10, -10), (10, 10), (-10, 10)].map { try GeoCoordinate(longitude: $0.0, latitude: $0.1) }
let square = GeoGeometry.place(Place(try GeoPolygon(shell: try GeoRing.closing(ring, edges: .greatCircle))))
let layer = try LayerSpec(id: "box", source: .input("box"), portrayal: .area)
let spec = try Presets.expand(MapRequest(subject: .world, extent: .world, projection: .equalEarth(centralMeridian: 0),
                                         layers: [layer], frame: try MapFrame(width: 400, height: 220)))
let map = try MapResolver(inputs: ["box": [AuthorFeature(id: "a", geometry: square)]]).resolve(spec)
print("code-only \(SVGRenderer().render(map).utf8.count)")
