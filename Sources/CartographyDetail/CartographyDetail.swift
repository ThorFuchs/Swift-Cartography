// SPDX-License-Identifier: Apache-2.0
@_exported import CartographyNaturalEarth
import Foundation

/// Natural Earth 1:10m world pack (detail for regional maps): same layers, schema and API as Standard.
///
/// The pack is a resource of this library only: linking this product embeds
/// exactly this profile, nothing is downloaded at build or run time. Every
/// load checks the file against the pin generated with it (`PackPin.swift`).
public enum CartographyDetail {
    /// Opens the bundled pack (reads and verifies it; keep the value, it is immutable and Sendable).
    public static func pack() throws(PinnedPackError) -> NaturalEarthPack {
        try NaturalEarthPack.openPinned(url: packURL, file: packFile, id: packID, byteCount: packByteCount, sha256: packSHA256)
    }

    /// Location of the bundled pack file.
    public static var packURL: URL? {
        Bundle.module.url(forResource: (packFile as NSString).deletingPathExtension, withExtension: "scpack")
    }

    /// The build receipt shipped next to the pack (counts, sources, SHA-256).
    public static var receiptURL: URL? {
        Bundle.module.url(forResource: packID, withExtension: "json")
    }
}
