import CryptoKit
import Foundation
import LexiconKit

/// Produces independently checksummed temporary files, including malformed but digest-valid test rows.
final class MorphologyFixture {
    let index = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let manifest = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    /// Writes a schema-one pack with one synthetic source unless a test overrides the header.
    init(rows: String, language: String = "en", version: UInt32 = 1, count: Int? = nil) throws {
        let rowCount = count ?? rows.split(separator: "\n").count
        let header = try JSONSerialization.data(withJSONObject: [
            "languageCode": language, "partOfSpeech": "noun", "sourceIDs": ["test"], "rowCount": rowCount,
        ])
        var data = Data("TFMORP01".utf8)
        withUnsafeBytes(of: version.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(header.count + 16).littleEndian) { data.append(contentsOf: $0) }
        data.append(header)
        data.append(contentsOf: rows.utf8)
        data.append(contentsOf: SHA256.hash(data: data))
        try data.write(to: index)
        try JSONSerialization.data(withJSONObject: [
            "languageCode": language, "sourceIDs": ["test"], "rowCount": rowCount,
            "projectionSHA256": SHA256.hash(data: Data(rows.utf8)).map { String(format: "%02x", $0) }.joined(),
            "schemaVersion": 1, "byteCount": data.count,
            "sha256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
        ]).write(to: manifest)
    }

    /// Requires an explicit language match for every successful open.
    func open(_ language: String = "en") throws -> LexiconMorphology {
        try LexiconMorphology(contentsOf: index, manifestURL: manifest, languageCode: language)
    }

    deinit {
        try? FileManager.default.removeItem(at: index)
        try? FileManager.default.removeItem(at: manifest)
    }
}
