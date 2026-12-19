// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import Cartography

@Test func packageNameIsSet() {
    #expect(Cartography.packageName == "Swift-Cartography")
}

@Test func umbrellaReExportsTheDomainAndGeoJSON() throws {
    let doc = try GeoJSONDecoder().decode(#"{"type":"Point","coordinates":[2.35,48.86]}"#)
    guard case .geometry(let g) = doc.content else { Issue.record("not a geometry"); return }
    #expect(g.planarBounds == .region(west: 2.35, east: 2.35, south: 48.86, north: 48.86))
}
