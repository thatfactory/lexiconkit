import CryptoKit
import Foundation
import LexiconKit

/// Recreates the producer's shared positive, collision and out-of-range fixture.
struct EquivalentFixture {
    typealias Object = [String: Any]
    let base: ModelFixture
    let companion: URL
    let directory: URL
    var rows: [Object]
    var manifest: Object

    /// Bind the synthetic files to freshly generated model and reading digests.
    init() throws {
        base = try ModelFixture()
        companion = try base.companion()
        directory = base.modelURL.deletingLastPathComponent().appending(path: "Equivalents")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        rows = [("Haus", "house", "casa"), ("See", "lake", "water"), ("See", "sea", "water")].enumerated().map {
            index, item in
            [
                "lemma": item.0, "englishGloss": item.1, "expression": item.2,
                "senseIndex": index, "lexemeIndex": min(index, 1),
                "canonicalReference": "canonical-sense-" + String(repeating: String(index), count: 64),
                "languageCode": index == 0 ? "pt" : "en", "kind": index == 0 ? "translation" : "englishHead",
                "scope": "lemma", "qualifiers": [], "proofIDs": [String(repeating: String(index + 3), count: 64)],
            ]
        }
        manifest = [
            "baseSHA256": try Self.digest(Data(contentsOf: base.modelURL)),
            "readingsSHA256": try Self.digest(Data(contentsOf: companion)),
            "sourceLockSHA256": String(repeating: "a", count: 64), "rulesSHA256": String(repeating: "b", count: 64),
            "formatVersion": 1, "normalizationVersion": 3, "buildID": "sense-v1", "languages": ["en", "pt"],
            "kinds": ["englishHead", "translation"],
        ]
    }

    /// Keep damaged fixture bytes consistent with the metadata unless deliberately testing truncation.
    func open(truncate: Bool = false, invalidEncoding: Bool = false) throws -> LexiconModel {
        var data = try encoded()
        if invalidEncoding {
            data[2] = 255
        }
        var metadata = manifest
        metadata["sha256"] = Self.digest(data)
        metadata["byteCount"] = data.count
        metadata["rowCount"] = rows.count
        if truncate {
            data.removeLast()
        }
        try data.write(to: directory.appending(path: "index.json"))
        try JSONSerialization.data(withJSONObject: metadata).write(to: directory.appending(path: "manifest.json"))
        return try LexiconModel(
            contentsOf: base.modelURL, manifestURL: base.manifestURL,
            readingsURL: companion, equivalentsDirectory: directory)
    }

    /// Serializes shared rows deterministically to compare their cross-repository SHA-256.
    func encoded() throws -> Data {
        try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys, .withoutEscapingSlashes]) + Data([10])
    }

    /// Computes the exact distribution digest for a fixture file.
    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
