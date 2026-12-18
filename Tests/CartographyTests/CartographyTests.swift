// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import Cartography

@Test func packageNameIsSet() {
    #expect(Cartography.packageName == "Swift-Cartography")
}
