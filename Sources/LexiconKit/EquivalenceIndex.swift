import CryptoKit
import Foundation

/// A verified projection of a single optional sense pack, keyed by dense sense position.
struct EquivalenceIndex {
    /// File metadata bound to the exact model and companion opened by the reader.
    private struct Manifest: Decodable {
        let formatVersion: UInt32
        let normalizationVersion: Int
        let buildID: String
        let sourceLockSHA256: String
        let rulesSHA256: String
        let baseSHA256: String
        let readingsSHA256: String
        let languages: [String]
        let kinds: [String]
        let rowCount: Int
        let byteCount: Int
        let sha256: String
    }

    /// A canonical reference must always point to exactly one anchored sense and vice versa.
    struct Row: Decodable {
        let senseIndex: Int
        let lexemeIndex: Int
        let lemma: String
        let englishGloss: String
        let canonicalReference: String
        let languageCode: String
        let expression: String
        let kind: String
        let proofIDs: [String]
        let scope: String
        let qualifiers: [String]
        let number: LexiconReading.Number?

        var key: (Int, String, String, String) {
            (senseIndex, languageCode, expression, kind)
        }

        var evidence: LexiconReading.Equivalent {
            .init(
                canonicalReference: canonicalReference, languageCode: languageCode, expression: expression,
                kind: kind, proofIDs: proofIDs, number: number)
        }

        var validRelation: Bool {
            switch kind {
            case "englishHead": languageCode == "en" && number == nil
            case "restriction":
                languageCode == "en" && number != nil && LexiconModel.normalizedGloss(englishGloss) == expression
            case "translation": ["pt", "pt-BR"].contains(languageCode) && number == nil
            default: false
            }
        }
    }

    let rows: [Int: [Row]]

    /// Verifies the two files before validating every reference against the mapped model.
    init(directory: URL, base: String, lock: String?, normalization: Int?, readings: Data) throws {
        let metadata = try Data(contentsOf: directory.appending(path: "manifest.json"))
        let manifest = try Self.decode(Manifest.self, from: metadata)
        guard manifest.formatVersion == 1 else {
            throw LexiconModelError.unsupportedFormat(manifest.formatVersion)
        }
        guard manifest.normalizationVersion == 3, manifest.normalizationVersion == normalization,
            manifest.buildID == "sense-v1", manifest.baseSHA256 == base,
            manifest.sourceLockSHA256 == lock, Self.isDigest(manifest.sourceLockSHA256),
            Self.isDigest(manifest.rulesSHA256), manifest.readingsSHA256 == Self.digest(readings)
        else {
            throw LexiconModelError.corruptArtifact("equivalent-binding")
        }
        let bytes = try Data(contentsOf: directory.appending(path: "index.json"), options: .mappedIfSafe)
        guard bytes.count == manifest.byteCount, Self.digest(bytes) == manifest.sha256 else {
            throw LexiconModelError.corruptArtifact("equivalent-checksum")
        }
        let records = try Self.decode([Row].self, from: bytes)
        guard records.count == manifest.rowCount,
            Set(records.map(\.languageCode)).sorted() == manifest.languages,
            Set(records.map(\.kind)).sorted() == manifest.kinds
        else {
            throw LexiconModelError.corruptArtifact("equivalent-metadata")
        }
        self.rows = try Self.group(records)
    }

    // MARK: - Private

    /// Admits canonical keys and a single explicit number restriction per sense, retaining competing senses.
    private static func group(_ records: [Row]) throws -> [Int: [Row]] {
        var groups: [Int: [Row]] = [:]
        var references = Set<String>()
        var restrictions = Set<Int>()
        var proofs = Set<String>()
        var previous: Row?
        for row in records {
            guard previous.map({ $0.key < row.key }) ?? true,
                row.scope == "lemma", row.qualifiers.isEmpty, row.validRelation,
                !row.expression.isEmpty, !row.englishGloss.isEmpty, !row.lemma.isEmpty,
                row.expression.utf8.elementsEqual(LexiconModel.normalizedGloss(row.expression).utf8),
                row.canonicalReference.hasPrefix("canonical-sense-"),
                isDigest(row.canonicalReference.dropFirst("canonical-sense-".count)),
                !row.proofIDs.isEmpty, row.proofIDs.allSatisfy({ isDigest($0) && proofs.insert($0).inserted }),
                row.proofIDs == Set(row.proofIDs).sorted(),
                row.number == nil || restrictions.insert(row.senseIndex).inserted
            else {
                throw LexiconModelError.corruptArtifact("equivalent-row")
            }
            if let previous, previous.senseIndex == row.senseIndex {
                guard previous.canonicalReference == row.canonicalReference, previous.lexemeIndex == row.lexemeIndex
                else {
                    throw LexiconModelError.corruptArtifact("equivalent-reference")
                }
            } else if !references.insert(row.canonicalReference).inserted {
                throw LexiconModelError.corruptArtifact("equivalent-reference")
            }
            groups[row.senseIndex, default: []].append(row)
            previous = row
        }
        return groups
    }

    /// JSONDecoder also understands non-UTF-8 encodings. Require the distribution encoding explicitly.
    private static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil,
            let result = try? JSONDecoder().decode(type, from: data)
        else {
            throw LexiconModelError.corruptArtifact("equivalent-json")
        }
        return result
    }

    /// Requires complete lowercase hexadecimal identifiers.
    private static func isDigest(_ text: some StringProtocol) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// Compares the exact installed bytes, including any embedded checksum.
    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
