import CryptoKit
import Foundation

/// Generates a minimal packed model and a posting-aligned reading companion for corruption tests.
final class ModelFixture {
    let manifestURL: URL
    let modelURL: URL

    /// Isolates every test in a fresh temporary directory.
    init() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        modelURL = root.appending(path: "German.lexicon")
        manifestURL = root.appending(path: "manifest.json")
        try Self.artifact().write(to: modelURL)
        try updateManifestChecksum()
    }

    deinit {
        try? FileManager.default.removeItem(at: modelURL.deletingLastPathComponent())
    }

    /// Constructs a tiny companion with a rare reading and one reviewed cue.
    func companion(sense: Int = 1) throws -> URL {
        let digest = SHA256.hash(data: try Data(contentsOf: modelURL)).map { String(format: "%02x", $0) }.joined()
        let header = try JSONSerialization.data(
            withJSONObject: [
                "baseSHA256": digest, "postingCount": 4,
                "cues": [["senseIndex": sense, "languageCode": "en", "text": "lakes", "number": "plural"]],
            ] as [String: Any])
        var bytes = Data("TFREAD01".utf8)
        Self.append(UInt32(1), to: &bytes)
        Self.append(UInt32(16 + header.count), to: &bytes)
        bytes.append(header)
        bytes.append(contentsOf: [1, 0, 16, 64, 1, 0, 0, 0])
        let hash = SHA256.hash(data: bytes)
        bytes.append(contentsOf: hash)
        let url = modelURL.deletingLastPathComponent().appending(path: "German.readings")
        try bytes.write(to: url)
        return url
    }

    /// Authorizes intentional changes to the synthetic model for deeper structural validation.
    func updateManifestChecksum() throws {
        let bytes = try Data(contentsOf: modelURL)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let manifest: [String: Any] = [
            "artifact": ["byteCount": bytes.count, "sha256": digest],
            "languageCode": "de",
            "modelVersion": 1,
            "sourceLockSHA256": String(repeating: "a", count: 64),
            "normalizationVersion": 3,
            "schemaVersion": 1,
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
    }

    // MARK: - Private

    /// Constructs noun and verb postings, including one homograph and one inflected surface.
    private static func artifact() -> Data {
        let strings = ["Haus", "Häuser", "See", "en", "house", "lake", "laufen", "noun", "sea", "verb"]
        let identifiers = Dictionary(uniqueKeysWithValues: strings.enumerated().map { ($1, UInt32($0)) })
        var stringRecords = Data()
        var stringBytes = Data()
        for string in strings {
            append(UInt32(stringBytes.count), to: &stringRecords)
            append(UInt32(string.utf8.count), to: &stringRecords)
            stringBytes.append(Data(string.utf8))
        }
        var lexemes = Data()
        for row: [UInt32] in [
            [identifiers["Haus"]!, identifiers["noun"]!, 0, 1],
            [identifiers["See"]!, identifiers["noun"]!, 1, 2],
            [identifiers["laufen"]!, identifiers["verb"]!, 3, 1],
        ] {
            for value in row { append(value, to: &lexemes) }
        }
        var senses = Data()
        for row: (UInt32, UInt32, UInt8) in [(0, 1, 3), (1, 1, 1), (2, 1, 2), (3, 0, 0)] {
            append(row.0, to: &senses)
            append(row.1, to: &senses)
            senses.append(row.2)
            senses.append(contentsOf: [0, 0, 0])
        }
        var glosses = Data()
        for text in ["house", "lake", "sea"] {
            append(identifiers["en"]!, to: &glosses)
            append(identifiers[text]!, to: &glosses)
            append(identifiers[text]!, to: &glosses)
        }
        var lookups = Data()
        for row: (UInt32, UInt32, UInt32) in [
            (identifiers["Haus"]!, 0, 1),
            (identifiers["Häuser"]!, 1, 1),
            (identifiers["See"]!, 2, 1),
            (identifiers["laufen"]!, 3, 1),
        ] {
            append(row.0, to: &lookups)
            append(row.1, to: &lookups)
            append(row.2, to: &lookups)
        }
        var postings = Data()
        for value: UInt64 in [1 << 32, (2 << 32), 1 | (1 << 32), 2 | (1 << 32)] {
            append(value, to: &postings)
        }
        let sections = [stringRecords, stringBytes, lexemes, senses, glosses, lookups, postings]
        var artifact = Data(repeating: 0, count: 256)
        var sectionOffsets: [(UInt64, UInt64)] = []
        for section in sections {
            sectionOffsets.append((UInt64(artifact.count), UInt64(section.count)))
            artifact.append(section)
        }
        artifact.replaceSubrange(0..<8, with: Data("TFLEX001".utf8))
        var header = Data()
        for value: UInt32 in [1, 1, 1, 1] { append(value, to: &header) }
        for value: UInt64 in [3, 4, 3, 4, 4, UInt64(strings.count)] { append(value, to: &header) }
        for section in sectionOffsets {
            append(section.0, to: &header)
            append(section.1, to: &header)
        }
        header.append(Data(repeating: 0, count: 64))
        artifact.replaceSubrange(8..<(8 + header.count), with: header)
        return artifact
    }

    /// Stores each packed integer using the base format’s little-endian representation.
    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}
