// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Why a bundled pack could not be opened. Nothing is fetched or substituted.
public enum PinnedPackError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The resource is not in the product's bundle.
    case missingResource(String)
    case unreadable(String, reason: String)
    /// The bytes on disk differ from the pin compiled into the library.
    case sizeMismatch(String, expected: Int, found: Int)
    case digestMismatch(String, expected: String, found: String)
    case pack(PackError)

    public var description: String {
        switch self {
        case .missingResource(let file): "bundled pack \(file) is missing from the resource bundle"
        case .unreadable(let file, let reason): "bundled pack \(file) cannot be read: \(reason)"
        case .sizeMismatch(let file, let e, let f): "bundled pack \(file) has \(f) bytes, pinned \(e)"
        case .digestMismatch(let file, let e, let f): "bundled pack \(file) has SHA-256 \(f), pinned \(e)"
        case .pack(let error): "bundled pack: \(error)"
        }
    }
}

extension NaturalEarthPack {
    /// Opens a pack shipped as a SwiftPM resource and checks it against the pin
    /// compiled into its resource library: exact byte count, whole-file SHA-256
    /// and manifest id. The file check replaces the per-section pass.
    public static func openPinned(url: URL?, file: String, id: String, byteCount: Int, sha256: String) throws(PinnedPackError) -> NaturalEarthPack {
        guard let url else { throw .missingResource(file) }
        let bytes: [UInt8]
        do {
            bytes = [UInt8](try Data(contentsOf: url, options: .mappedIfSafe))
        } catch {
            throw .unreadable(file, reason: "\(error)")
        }
        guard bytes.count == byteCount else { throw .sizeMismatch(file, expected: byteCount, found: bytes.count) }
        let digest = SHA256.hex(bytes[...])
        guard digest == sha256 else { throw .digestMismatch(file, expected: sha256, found: digest) }
        let pack: NaturalEarthPack
        do throws(PackError) {
            pack = try NaturalEarthPack(bytes: bytes, verifyChecksums: false)
        } catch {
            throw .pack(error)
        }
        guard pack.manifest.id == id else { throw .pack(.manifest("id \(pack.manifest.id), pinned \(id)")) }
        return pack
    }
}
