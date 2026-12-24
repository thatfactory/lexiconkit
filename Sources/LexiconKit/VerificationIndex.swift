import CryptoKit
import Foundation

/// A manifest-pinned companion for multilingual verification. Proof identities are flat, never recursive.
package struct VerificationIndex: Sendable {
    package struct Row: Decodable, Equatable, Sendable {
        package let senseIndex, lexemeIndex: Int
        package let canonicalReference, lemma, englishGloss, expression: String
        package let plural: String?
        package let numberRestriction: LexiconReading.Number?
        package let languageCode, region, relation, domain, register: String
        package let rivals, proofIDs: [String]
    }

    package struct Cue: Decodable, Equatable, Sendable {
        package let id, reference, german, translation, languageCode: String
    }

    private struct Proof: Decodable {
        let id, sourceID, recordSHA256, field: String
    }

    private struct Binding: Decodable {
        let count, byteCount: Int
        let sha256: String
    }

    private struct Manifest: Decodable {
        let formatVersion, normalizationVersion: Int
        let buildID, sourceLockSHA256, nativeLockSHA256, rulesSHA256, ledgerSHA256, baseSHA256, readingsSHA256: String
        let reviewMetadataSHA256: String
        let files: [String: Binding]
    }

    let competitors: [String: [LexiconReading.Competitor]]
    let rows: [Int: [Row]]
    let cues: [String: [Cue]]

    init(directory: URL, pin: String, base: String, lock: String?, normalization: Int?, readings: Data) throws {
        do {
            let kind = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard kind.isDirectory == true, kind.isSymbolicLink != true else {
                throw LexiconModelError.corruptArtifact("verification-directory")
            }
            func read(_ name: String) throws -> Data {
                let url = directory.appending(path: name)
                let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard flags.isRegularFile == true, flags.isSymbolicLink != true else {
                    throw LexiconModelError.corruptArtifact("verification-resource")
                }
                return try Data(contentsOf: url, options: .mappedIfSafe)
            }
            let metadata = try read("manifest.json")
            guard Self.digest(metadata) == pin else { throw LexiconModelError.corruptArtifact("verification-pin") }
            let decoder = JSONDecoder()
            let manifest = try decoder.decode(Manifest.self, from: metadata)
            guard manifest.formatVersion == 2, manifest.normalizationVersion == 3, normalization == 3,
                manifest.buildID == "verification-v2", manifest.baseSHA256 == base, manifest.sourceLockSHA256 == lock,
                [
                    manifest.nativeLockSHA256, manifest.reviewMetadataSHA256, manifest.rulesSHA256,
                    manifest.ledgerSHA256, manifest.sourceLockSHA256,
                ]
                .allSatisfy(Self.isDigest),
                manifest.readingsSHA256 == Self.digest(readings),
                Set(manifest.files.keys) == ["index.json", "proofs.json", "cues.json", "competitors.json"]
            else { throw LexiconModelError.corruptArtifact("verification-binding") }

            func load<Item: Decodable>(_ name: String, _: Item.Type, batched: Bool = false) throws -> [Item] {
                let bytes = try read(name)
                guard let binding = manifest.files[name], bytes.count == binding.byteCount,
                    Self.digest(bytes) == binding.sha256, !bytes.contains(0),
                    let items = try? Self.decode(bytes, as: Item.self, batched: batched), items.count == binding.count
                else { throw LexiconModelError.corruptArtifact("verification-file") }
                return items
            }
            let alternatives = try load("competitors.json", LexiconReading.Competitor.self)
            let keys = alternatives.map { [$0.lemma, $0.gender.rawValue, $0.recordSHA256] }
            guard Set(keys).sorted(by: { $0.lexicographicallyPrecedes($1) }) == keys,
                alternatives.allSatisfy({
                    !$0.lemma.isEmpty && $0.lexemeIndex >= 0 && $0.formIndex >= 0
                        && ($0.sourceID.hasPrefix("dewiktionary-") || $0.sourceID.hasPrefix("wikidata-lexemes-de-"))
                        && Self.isDigest($0.recordSHA256)
                })
            else { throw LexiconModelError.corruptArtifact("verification-competitor") }
            competitors = Dictionary(grouping: alternatives, by: \.lemma)
            let identifiers = try autoreleasepool {
                let proofs = try load("proofs.json", Proof.self, batched: true)
                guard
                    proofs.allSatisfy({
                        Self.isDigest($0.id) && Self.isDigest($0.recordSHA256) && !$0.sourceID.isEmpty
                            && !$0.field.isEmpty
                    })
                else { throw LexiconModelError.corruptArtifact("verification-proof") }
                return proofs.map(\.id)
            }
            let records = try load("index.json", Row.self, batched: true)
            let contexts = try load("cues.json", Cue.self)
            guard zip(identifiers, identifiers.dropFirst()).allSatisfy({ $0 < $1 }),
                identifiers == records.flatMap(\.proofIDs),
                Set(contexts.map(\.id)).count == contexts.count,
                contexts.allSatisfy({
                    !$0.id.isEmpty && !$0.german.isEmpty && !$0.translation.isEmpty
                        && ["en", "pt", "pt-BR"].contains($0.languageCode)
                })
            else { throw LexiconModelError.corruptArtifact("verification-proof") }
            var identities = Set<[String]>()
            var scopes: [String: LexiconReading.Number] = [:]
            var references: [String: Int] = [:]
            var offsets: [Int: String] = [:]
            for row in records {
                guard
                    identities.insert([
                        row.canonicalReference, row.languageCode, row.expression, row.relation, row.region,
                    ]).inserted, row.senseIndex >= 0, row.lexemeIndex >= 0, row.proofIDs.count == 1,
                    row.canonicalReference.hasPrefix("canonical-sense-"),
                    Self.isDigest(String(row.canonicalReference.dropFirst("canonical-sense-".count))),
                    (references[row.canonicalReference] ?? row.senseIndex) == row.senseIndex,
                    (offsets[row.senseIndex] ?? row.canonicalReference) == row.canonicalReference,
                    ![row.expression, row.domain, row.register, row.englishGloss, row.lemma].contains(""),
                    row.plural != "",
                    ["en", "pt", "pt-BR"].contains(row.languageCode),
                    row.languageCode == "pt-BR"
                        ? ["explicitBR", "reviewedForBrazil"].contains(row.region) : row.region == "generic",
                    row.languageCode == "en"
                        ? ["linkedList", "englishHead"].contains(row.relation)
                        : ["anchoredWitness", "translation"].contains(row.relation)
                else { throw LexiconModelError.corruptArtifact("verification-scope") }
                if let restriction = row.numberRestriction {
                    let key = [row.canonicalReference, row.languageCode, row.expression].joined(separator: "|")
                    guard (scopes[key] ?? restriction) == restriction,
                        restriction != .singular || row.plural == nil
                    else { throw LexiconModelError.corruptArtifact("verification-restriction") }
                    scopes[key] = restriction
                }
                references[row.canonicalReference] = row.senseIndex
                offsets[row.senseIndex] = row.canonicalReference
            }
            guard contexts.allSatisfy({ references[$0.reference] != nil }) else {
                throw LexiconModelError.corruptArtifact("verification-context")
            }
            rows = Dictionary(grouping: records, by: \.senseIndex)
            cues = Dictionary(grouping: contexts, by: \.reference)
        } catch let error as LexiconModelError {
            throw error
        } catch { throw LexiconModelError.corruptArtifact("verification-resource") }
    }

    /// Large arrays use a comma and line feed between complete groups of objects.
    /// Decode each group separately to bound temporary JSON storage during model open.
    private static func decode<Item: Decodable>(_ bytes: Data, as: Item.Type, batched: Bool) throws -> [Item] {
        let decoder = JSONDecoder()
        guard batched else {
            guard String(data: bytes, encoding: .utf8) != nil else {
                throw LexiconModelError.corruptArtifact("verification-file")
            }
            return try decoder.decode([Item].self, from: bytes)
        }
        guard bytes.first == UInt8(ascii: "["), bytes.last == UInt8(ascii: "]") else {
            throw LexiconModelError.corruptArtifact("verification-file")
        }
        if bytes.count == 2 { return [] }
        var result: [Item] = []
        let separator = Data(",\n".utf8)
        let end = bytes.count - 1
        var position = 1
        while true {
            let boundary = bytes.range(of: separator, in: position..<end)
            let stop = boundary?.lowerBound ?? end
            let batch: [Item] = try autoreleasepool {
                var chunk = Data("[".utf8)
                chunk.append(bytes[position..<stop])
                chunk.append(UInt8(ascii: "]"))
                guard String(data: chunk, encoding: .utf8) != nil else {
                    throw LexiconModelError.corruptArtifact("verification-file")
                }
                return try decoder.decode([Item].self, from: chunk)
            }
            guard !batch.isEmpty else { throw LexiconModelError.corruptArtifact("verification-file") }
            result.append(contentsOf: batch)
            guard let boundary else { return result }
            position = boundary.upperBound
        }
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func isDigest(_ key: String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
