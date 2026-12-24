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
                return try Data(contentsOf: url)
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
                Set(manifest.files.keys) == ["index.json", "proofs.json", "cues.json"]
            else { throw LexiconModelError.corruptArtifact("verification-binding") }

            func load<Item: Decodable>(_ name: String, _: Item.Type) throws -> [Item] {
                let bytes = try read(name)
                guard let binding = manifest.files[name], bytes.count == binding.byteCount,
                    Self.digest(bytes) == binding.sha256, !bytes.contains(0),
                    String(data: bytes, encoding: .utf8) != nil,
                    let items = try? decoder.decode([Item].self, from: bytes), items.count == binding.count
                else { throw LexiconModelError.corruptArtifact("verification-file") }
                return items
            }
            let records = try load("index.json", Row.self)
            let proofs = try load("proofs.json", Proof.self)
            let contexts = try load("cues.json", Cue.self)
            let identifiers = proofs.map(\.id)
            guard identifiers == Set(identifiers).sorted(), identifiers == records.flatMap(\.proofIDs),
                proofs.allSatisfy({
                    Self.isDigest($0.id) && Self.isDigest($0.recordSHA256) && !$0.sourceID.isEmpty && !$0.field.isEmpty
                }),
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

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func isDigest(_ key: String) -> Bool {
        key.utf8.count == 64 && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
